"""What an application does with Django. Every line that it prints has to be the same on both servers."""
import datetime, decimal, io, os, uuid
os.environ["DJANGO_SETTINGS_MODULE"] = "settings"
import django
django.setup()
from django.contrib.auth.models import Group, Permission, User
from django.contrib.postgres.aggregates import ArrayAgg, StringAgg
from django.contrib.postgres.search import SearchQuery, SearchRank, SearchVector
from django.core.management import call_command
from django.core.paginator import Paginator
from django.db import IntegrityError, DataError, connection, models, transaction
from django.db.models import Avg, Case, Count, Exists, F, Max, OuterRef, Prefetch, Q, Subquery, Sum, Value, When, Window
from django.db.models.functions import Coalesce, Concat, ExtractYear, Length, Lower, Rank, RowNumber, TruncMonth
from django.test import Client
from shop.models import Author, Post, Stay, Topic

UTC = datetime.timezone.utc


def say(what, value):
    print(f"{what}: {value!r}", flush=True)


def fails(what, run):
    try:
        with transaction.atomic():
            say(what, ("no error", run()))
    except (IntegrityError, DataError) as e:
        d = e.__cause__.diag
        say(what, (type(e).__name__, d.sqlstate, d.message_primary, d.message_detail, d.constraint_name, d.table_name, d.column_name))


def command(*a, **k):
    out = io.StringIO()
    call_command(*a, stdout=out, no_color=True, **k)
    return out.getvalue()


command("makemigrations", "shop")
print(command("sqlmigrate", "shop", "0001"))
say("migrate", command("migrate").count(" OK"))
say("again", "No migrations to apply" in command("migrate"))
say("check", command("check", database=["default"]))
print("\n".join(l for l in command("inspectdb").splitlines() if not l.startswith("#")))
say("back to none", command("migrate", "shop", "zero").count(" OK"))
say("and there", command("migrate").count(" OK"))

ann = Author.objects.create(email="ann@x.org", name="Ann", role="admin", tags=["a", "b c", 'd"e'], profile={"city": "Porto", "n": [1, 2.5, None]})
bob = Author.objects.create(email="bob@x.org", boss=ann)
t = Topic.objects.create(id=uuid.UUID("6f9619ff-8b86-4d01-b42d-00cf4fc964ff"), name="t")
at = datetime.datetime(2024, 2, 29, 12, 30, 0, 123456, tzinfo=UTC)
made = Post.objects.bulk_create([
    Post(author=ann, title="Running dogs", likes=3, price=decimal.Decimal("12.50"), day=datetime.date(2024, 1, 31), at=at, took=datetime.timedelta(days=1, seconds=90), raw=b"\0\xff"),
    Post(author=ann, title="Two"), Post(author=bob, title="Three", likes=9)])
say("made", [(p.pk, p.shout) for p in made])
made[0].topics.add(t)
made[2].topics.set([t, Topic.objects.get_or_create(name="u")[0]])
say("topics", list(made[2].topics.order_by("name").values_list("name", flat=True)))
p = Post.objects.select_related("author__boss").get(title="Running dogs")
say("read", (p.price, p.day, p.at, p.took, bytes(p.raw), p.author.tags, p.author.profile, p.author.boss))
say("prefetch", [(a.email, [(p.title, [t.name for t in p.topics.all()]) for p in a.posts.all()]) for a in Author.objects.prefetch_related(Prefetch("posts", Post.objects.order_by("-likes")), "posts__topics").order_by("pk")])
say("bulk upsert", len(Author.objects.bulk_create([Author(email="bob@x.org", name="Bob"), Author(email="cat@x.org", name="Cat")], update_conflicts=True, unique_fields=["email"], update_fields=["name"])))
say("update or create", [Author.objects.update_or_create(email="cat@x.org", defaults={"name": "Cathy"})[1], Author.objects.get_or_create(email="dan@x.org")[1]])
say("lookups", list(Author.objects.filter(Q(name__icontains="AN") | Q(email__iregex=r"^B.B"), ~Q(name="x")).exclude(email__endswith=".com").order_by("pk").values("pk", "name")))
say("json", list(Author.objects.filter(profile__city="Porto", profile__n__0=1, profile__has_key="n").values_list("profile__n", flat=True)))
say("array", list(Author.objects.filter(tags__contains=["a"], tags__len=3, tags__1="b c").values_list("tags", flat=True)))
say("spanning", list(Author.objects.filter(posts__topics__name="t", posts__likes__gte=3).distinct().order_by("pk").values_list("email", flat=True)))
say("annotate", list(Author.objects.annotate(n=Count("posts"), likes=Coalesce(Sum("posts__likes"), 0), hot=Count("posts", filter=Q(posts__likes__gt=5))).filter(n__gt=0).order_by("-likes").values_list("email", "n", "likes", "hot")))
say("aggregate", Post.objects.aggregate(Avg("likes"), Max("price"), all=ArrayAgg("title", order_by="title"), text=StringAgg("title", delimiter=Value(";"), order_by="-title")))
say("subquery", list(Author.objects.annotate(best=Subquery(Post.objects.filter(author=OuterRef("pk")).order_by("-likes").values("title")[:1]), has=Exists(Post.objects.filter(author=OuterRef("pk")))).order_by("pk").values_list("best", "has")))
say("window", list(Post.objects.annotate(r=Window(Rank(), partition_by="author", order_by=F("likes").desc()), n=Window(RowNumber(), order_by="pk")).filter(r=1).order_by("pk").values_list("title", "r", "n")))
say("functions", list(Post.objects.annotate(y=ExtractYear("at"), m=TruncMonth("at"), s=Concat(Lower("title"), Value("-"), Length("title"), output_field=models.TextField())).order_by("pk").values_list("y", "m", "s")))
say("case", list(Post.objects.order_by("pk").values_list(Case(When(likes__gt=5, then=Value("hot")), default=Value("cold")), flat=True)))
say("dates", (list(Post.objects.dates("day", "month")), list(Post.objects.datetimes("at", "hour"))))
say("search", list(Post.objects.annotate(v=SearchVector("title", config="english"), rank=SearchRank(SearchVector("title", config="english"), SearchQuery("dog", config="english"))).filter(v=SearchQuery("dog & run", search_type="raw", config="english")).values_list("title", "rank")))
say("union", list(Author.objects.values_list("email").union(Post.objects.values_list("title"), all=False).order_by("email")[:3]))
say("pages", [[a.pk for a in page] for page in Paginator(Author.objects.order_by("pk"), 3)])
say("iterator", sum(1 for _ in Author.objects.iterator(chunk_size=2)))
say("update", (Post.objects.filter(likes__gt=2).update(likes=F("likes") * 2), list(Post.objects.order_by("pk").values_list("likes", flat=True))))
say("bulk update", Post.objects.bulk_update([Post(pk=p.pk, likes=p.pk) for p in made], ["likes"]))
say("in bulk", sorted(Post.objects.in_bulk([1, 2, 99])))
say("explain", "Scan" in Post.objects.filter(pk=1).explain())
with transaction.atomic():
    say("locked", list(Author.objects.select_for_update(skip_locked=True, of=("self",)).filter(pk=1).values_list("pk", flat=True)))

fails("unique", lambda: Author.objects.create(email="ann@x.org"))
fails("lower", lambda: Author.objects.create(email="ANN@x.org"))
fails("check", lambda: Author.objects.create(email="e@x.org", role="boss"))
fails("positive", lambda: Post.objects.filter(pk=1).update(likes=-1))
fails("too long", lambda: Post.objects.create(author=ann, title="x" * 81))
fails("raw foreign key", lambda: (Post.objects.create(author_id=999, title="x"), connection.check_constraints()))
Stay.objects.create(during=(datetime.date(2024, 1, 1), datetime.date(2024, 1, 10)))
fails("overlap", lambda: Stay.objects.create(during=(datetime.date(2024, 1, 5), datetime.date(2024, 1, 6))))
with transaction.atomic():
    # A key that can wait: the two change places.
    Post.objects.filter(pk=1).update(title="Two")
    Post.objects.filter(pk=2).update(title="Running dogs")
say("swapped", list(Post.objects.order_by("pk").values_list("title", "shout")))
say("deleted", ann.delete())
say("left", (Post.objects.count(), Author.objects.get(email="bob@x.org").boss_id))

# What comes with Django: users, groups, sessions and the admin.
boss = User.objects.create_superuser("root", "root@x.org", "secret")
g = Group.objects.create(name="staff")
g.permissions.set(Permission.objects.filter(content_type__app_label="shop", codename__startswith="view"))
plain = User.objects.create_user("plain", password="x")
plain.groups.add(g)
say("rights", (sorted(plain.get_all_permissions()), plain.has_perm("shop.view_post"), plain.has_perm("shop.add_post")))
c = Client(SERVER_NAME="localhost")
say("login", (c.login(username="root", password="wrong"), c.login(username="root", password="secret"), len(c.session.keys())))
c.logout()
say("dump", len(command("dumpdata", "shop", "auth.group").split('"model"')) - 1)
say("flush", (command("flush", interactive=False), Author.objects.count(), Author.objects.create(email="z@x.org").pk))
