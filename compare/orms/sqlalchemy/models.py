import datetime, decimal, enum, uuid
from sqlalchemy import CheckConstraint, Column, Computed, Enum, ForeignKey, Identity, Index, LargeBinary, Numeric, String, Table, Text, UniqueConstraint, func, text
from sqlalchemy.dialects.postgresql import ARRAY, JSONB, INT4RANGE, TSVECTOR
from sqlalchemy.ext.hybrid import hybrid_property
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship


class Base(DeclarativeBase):
    pass


class Role(enum.Enum):
    user = "user"
    admin = "admin"


post_topics = Table("post_topics", Base.metadata,
    Column("post_id", ForeignKey("posts.id", ondelete="CASCADE"), primary_key=True), Column("topic_id", ForeignKey("topics.id"), primary_key=True))


class User(Base):
    __tablename__ = "users"
    id: Mapped[int] = mapped_column(primary_key=True)
    email: Mapped[str] = mapped_column(String(120), unique=True)
    name: Mapped[str | None]
    role: Mapped[Role] = mapped_column(Enum(Role, name="role"), server_default="user")
    tags: Mapped[list[str]] = mapped_column(ARRAY(Text), server_default="{}")
    profile: Mapped[dict] = mapped_column(JSONB, server_default=text("'{}'::jsonb"))
    joined: Mapped[datetime.datetime] = mapped_column(server_default=func.now())
    boss_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"))
    boss: Mapped["User | None"] = relationship(remote_side=[id])
    posts: Mapped[list["Post"]] = relationship(back_populates="author", cascade="all, delete-orphan", order_by="Post.id")
    __table_args__ = (Index("users_lower", func.lower(email), unique=True), Index("users_profile", profile, postgresql_using="gin"))


class Post(Base):
    __tablename__ = "posts"
    id: Mapped[int] = mapped_column(Identity(always=True), primary_key=True)
    author_id: Mapped[int] = mapped_column(ForeignKey("users.id"))
    title: Mapped[str] = mapped_column(String(80))
    likes: Mapped[int] = mapped_column(default=0)
    price: Mapped[decimal.Decimal | None] = mapped_column(Numeric(10, 2))
    day: Mapped[datetime.date | None]
    took: Mapped[datetime.timedelta | None]
    raw: Mapped[bytes | None] = mapped_column(LargeBinary)
    ages = mapped_column(INT4RANGE)
    words = mapped_column(TSVECTOR, Computed("to_tsvector('english', title)", persisted=True))
    version: Mapped[int] = mapped_column()
    author: Mapped[User] = relationship(back_populates="posts")
    topics: Mapped[list["Topic"]] = relationship(secondary=post_topics, order_by="Topic.name")
    __mapper_args__ = {"version_id_col": version}
    __table_args__ = (UniqueConstraint("author_id", "title", name="one_title"), CheckConstraint("likes >= 0", name="likes_up"),
                      Index("liked", likes.desc(), postgresql_where=text("price IS NOT NULL")))

    @hybrid_property
    def popular(self):
        return self.likes > 5


class Topic(Base):
    __tablename__ = "topics"
    id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    name: Mapped[str] = mapped_column(unique=True)
