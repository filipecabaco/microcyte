"""What an application does with SQLAlchemy and Alembic. Every line that it prints has to be the same on both servers."""
import datetime, decimal, os, uuid
from alembic.autogenerate import compare_metadata, produce_migrations, render_python_code
from alembic.migration import MigrationContext
from alembic.operations import Operations
from psycopg.types.range import Range
from sqlalchemy import Column, Integer, String, and_, case, create_engine, delete, event, func, insert, inspect, literal, or_, select, text, tuple_, update
from sqlalchemy.dialects.postgresql import insert as upsert
from sqlalchemy.exc import DBAPIError
from sqlalchemy.orm import Session, aliased, joinedload, raiseload, selectinload, subqueryload, with_loader_criteria
from sqlalchemy.orm.exc import StaleDataError
from models import Base, Post, Role, Topic, User, post_topics

engine = create_engine(os.environ["DATABASE_URL"].replace("postgresql://", "postgresql+psycopg://"))


def say(what, value):
    print(f"{what}: {value!r}", flush=True)


def fails(what, run):
    try:
        say(what, ("no error", run()))
    except DBAPIError as e:
        d = e.orig.diag
        say(what, (type(e).__name__, d.sqlstate, d.message_primary, d.message_detail, d.constraint_name, d.table_name, d.column_name))
    except StaleDataError as e:
        say(what, str(e))


# Migrations: what Alembic would do, done, and then nothing more to do.
with engine.begin() as c:
    m = MigrationContext.configure(c, opts={"compare_server_default": True, "compare_type": True})
    made = produce_migrations(m, Base.metadata)
    print(render_python_code(made.upgrade_ops))
    Base.metadata.create_all(c)
with engine.begin() as c:
    m = MigrationContext.configure(c, opts={"compare_server_default": True, "compare_type": True})
    say("nothing left", compare_metadata(m, Base.metadata))
    op = Operations(m)
    op.add_column("topics", Column("extra", Integer, server_default="7"))
    op.alter_column("topics", "extra", new_column_name="more", type_=String(20), existing_type=Integer)
    op.create_index("topics_more", "topics", ["more"])
    op.create_check_constraint("more_short", "topics", "length(more) < 10")
    say("changed", [x[0] for x in compare_metadata(m, Base.metadata)])
    op.drop_column("topics", "more")
i = inspect(engine)
for t in sorted(i.get_table_names()):
    say(t, [(k["name"], str(k["type"]), k["nullable"], k["default"], k.get("identity"), k.get("computed")) for k in i.get_columns(t)])
    say(f"{t} keys", (i.get_pk_constraint(t), i.get_foreign_keys(t), i.get_unique_constraints(t), i.get_check_constraints(t)))
    say(f"{t} indexes", sorted(i.get_indexes(t), key=lambda x: x["name"]))
say("enums", i.get_enums())

joined = datetime.datetime(2024, 2, 29, 12, 30, 0, 123456)
with Session(engine) as s:
    ann = User(email="ann@x.org", name="Ann", role=Role.admin, tags=["a", "b c", 'd"e'], profile={"city": "Porto", "n": [1, 2.5, None]}, joined=joined)
    bob = User(email="bob@x.org", joined=joined, boss=ann)
    t = Topic(id=uuid.UUID("6f9619ff-8b86-4d01-b42d-00cf4fc964ff"), name="t")
    ann.posts = [Post(title="Running dogs", likes=3, price=decimal.Decimal("12.5"), day=datetime.date(2024, 1, 31), took=datetime.timedelta(days=1, seconds=90), raw=b"\0\xff", ages=Range(1, 5), topics=[t]), Post(title="Two")]
    bob.posts = [Post(title="Three", likes=9, topics=[t, Topic(name="u")])]
    s.add_all([ann, bob])
    s.commit()
    p = s.scalars(select(Post).where(Post.title == "Running dogs")).one()
    say("read", (p.id, p.price, p.day, p.took, p.raw, p.ages, p.words, p.version, p.author.role, p.author.profile, p.author.tags, p.author.joined))
    s.add_all([User(email=f"u{n}@x.org", joined=joined) for n in range(5)])
    s.flush()
    say("many", [u.id for u in s.scalars(select(User).order_by(User.id))])
    s.commit()

with Session(engine) as s:
    for how in (joinedload, selectinload, subqueryload):
        say(how.__name__, [(u.email, [(p.title, [t.name for t in p.topics]) for p in u.posts]) for u in s.scalars(select(User).options(how(User.posts).selectinload(Post.topics)).where(User.id < 4).order_by(User.id)).unique()])
        s.expunge_all()
    boss = aliased(User)
    say("self join", s.execute(select(User.email, boss.email).join(User.boss.of_type(boss))).all())
    say("any", s.scalars(select(User.email).where(User.posts.any(Post.popular))).all())
    say("array", s.scalars(select(User.email).where(User.tags.contains(["a"]), User.tags.overlap(["b c", "z"]))).all())
    say("json", s.execute(select(User.profile["city"].astext, User.profile["n"][1].as_float()).where(User.profile.contains({"city": "Porto"}))).all())
    say("range", s.scalars(select(Post.title).where(Post.ages.contains(3))).all())
    say("search", s.scalars(select(Post.title).where(Post.words.bool_op("@@")(func.websearch_to_tsquery("english", "dog run")))).all())
    say("group", s.execute(select(User.name, func.count(Post.id), func.sum(Post.likes), func.avg(Post.likes)).join(Post).group_by(User.id).having(func.count() > 0).order_by(User.id)).all())
    say("filter", s.execute(select(func.count().filter(Post.likes > 2), func.array_agg(Post.title.distinct()), func.percentile_cont(0.5).within_group(Post.likes)).select_from(Post)).all())
    say("window", s.execute(select(Post.title, func.rank().over(partition_by=Post.author_id, order_by=Post.likes.desc()), func.lag(Post.title).over(order_by=Post.id)).order_by(Post.id)).all())
    say("case", s.execute(select(case((Post.likes > 5, "hot"), (Post.likes > 0, "warm"), else_="cold")).order_by(Post.id)).scalars().all())
    say("tuple", s.scalars(select(Post.title).where(tuple_(Post.author_id, Post.likes).in_([(1, 3), (2, 9)])).order_by(Post.id)).all())
    tree = select(User.id, User.email, literal(0).label("depth")).where(User.boss_id.is_(None), User.posts.any()).cte("tree", recursive=True)
    tree = tree.union_all(select(User.id, User.email, tree.c.depth + 1).join(tree, User.boss_id == tree.c.id))
    say("recursive", s.execute(select(tree).order_by(tree.c.depth)).all())
    top = select(Post.title, Post.likes).where(Post.author_id == User.id).order_by(Post.likes.desc()).limit(1).lateral()
    say("lateral", s.execute(select(User.email, top.c.title).join(top, literal(True)).order_by(User.id)).all())
    say("union", s.execute(select(User.email).union(select(Post.title)).order_by("email").limit(3)).all())
    say("stream", sum(len(part) for part in s.execute(select(func.generate_series(1, 2500)).execution_options(yield_per=400)).partitions()))
    say("locked", s.scalars(select(User.id).where(User.id == 1).with_for_update(nowait=True, of=User)).all())
    s.rollback()

    row = upsert(User).values(email="bob@x.org", name="Bob", joined=joined)
    say("upsert", s.execute(row.on_conflict_do_update(index_elements=[User.email], set_={"name": row.excluded.name}, where=User.name.is_(None)).returning(User.id, User.name)).all())
    say("nothing", s.execute(upsert(User).values(email="bob@x.org").on_conflict_do_nothing().returning(User.id)).all())
    say("insert many", s.scalars(insert(User).returning(User.email, sort_by_parameter_order=True), [{"email": f"m{n}@x.org", "joined": joined} for n in range(3)]).all())
    say("update", s.execute(update(Post).where(Post.likes > 2).values(likes=Post.likes * 2).returning(Post.id, Post.likes).execution_options(synchronize_session=False)).all())
    say("update from", s.execute(update(Post).where(Post.author_id == User.id, User.email == "bob@x.org").values(title=User.email + "!").returning(Post.title)).all())
    say("delete", s.execute(delete(User).where(User.email.like("m%")).returning(User.email)).all())
    s.commit()

with Session(engine) as s:
    def add(x):
        with s.begin_nested():
            s.add(x)
    fails("unique", lambda: add(User(email="ann@x.org")))
    fails("lower", lambda: add(User(email="ANN@x.org")))
    fails("foreign key", lambda: add(Post(title="x", author_id=99)))
    fails("check", lambda: add(Post(title="x", author_id=1, likes=-1)))
    fails("too long", lambda: add(Post(title="x" * 81, author_id=1)))
    fails("not null", lambda: add(User(name="x", joined=joined)))
    fails("still used", lambda: s.execute(delete(User).where(User.id == 1)))
    s.rollback()
    with Session(engine) as other:
        mine, theirs = s.get(Post, 2), other.get(Post, 2)
        theirs.likes = 50
        other.commit()
        mine.likes = 60
        fails("stale", s.commit)
        s.rollback()
    s.delete(s.scalars(select(User).where(User.email == "ann@x.org")).one())
    s.commit()
    say("left", (s.scalar(select(func.count(Post.id))), s.scalar(select(func.count()).select_from(post_topics)), s.scalars(select(User.boss_id).where(User.email == "bob@x.org")).all()))
with engine.connect().execution_options(isolation_level="SERIALIZABLE") as c:
    say("isolation", (c.get_isolation_level(), c.scalar(text("show transaction_isolation"))))
Base.metadata.drop_all(engine)
say("dropped", (inspect(engine).get_table_names(), inspect(engine).get_enums()))
