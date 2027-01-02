import uuid
from django.contrib.postgres.constraints import ExclusionConstraint
from django.contrib.postgres.fields import ArrayField, DateRangeField, RangeOperators
from django.contrib.postgres.indexes import GinIndex
from django.db import models
from django.db.models.functions import Lower, Upper


class Author(models.Model):
    class Role(models.TextChoices):
        USER = "user"
        ADMIN = "admin"
    email = models.EmailField(unique=True)
    name = models.CharField(max_length=40, blank=True, db_index=True)
    role = models.CharField(max_length=10, choices=Role, default=Role.USER, db_default="user")
    tags = ArrayField(models.CharField(max_length=20), default=list)
    profile = models.JSONField(default=dict)
    boss = models.ForeignKey("self", null=True, on_delete=models.SET_NULL, related_name="staff")

    class Meta:
        constraints = [models.UniqueConstraint(Lower("email"), name="author_lower"), models.CheckConstraint(condition=models.Q(role__in=["user", "admin"]), name="author_role")]
        indexes = [GinIndex(fields=["profile"], name="author_profile")]


class Topic(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4)
    name = models.SlugField(unique=True)


class Post(models.Model):
    author = models.ForeignKey(Author, on_delete=models.CASCADE, related_name="posts")
    title = models.CharField(max_length=80)
    likes = models.PositiveIntegerField(default=0)
    price = models.DecimalField(max_digits=10, decimal_places=2, null=True)
    day = models.DateField(null=True)
    at = models.DateTimeField(null=True)
    took = models.DurationField(null=True)
    raw = models.BinaryField(null=True)
    shout = models.GeneratedField(expression=Upper("title"), output_field=models.CharField(max_length=80), db_persist=True)
    topics = models.ManyToManyField(Topic)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["author", "title"], name="one_title", deferrable=models.Deferrable.DEFERRED)]
        indexes = [models.Index(fields=["-likes"], condition=models.Q(price__isnull=False), name="liked", include=["title"])]


class Stay(models.Model):
    during = DateRangeField()

    class Meta:
        constraints = [ExclusionConstraint(name="no_overlap", expressions=[("during", RangeOperators.OVERLAPS)])]
