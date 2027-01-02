# What an application does with ActiveRecord. Every line that it prints has to be the same on both servers.
require "active_record"
require "stringio"

ActiveRecord::Base.establish_connection(ENV.fetch("DATABASE_URL"))
ActiveRecord.default_timezone = :utc
ActiveRecord::Migration.verbose = false
$stdout.sync = true

def say(what, value) = puts("#{what}: #{value.inspect}")
def fails(what)
  ActiveRecord::Base.transaction(requires_new: true) { say(what, ["no error", yield]) }
rescue ActiveRecord::ActiveRecordError => e
  say(what, [e.class.name, e.message.lines.map(&:strip)])
end

class CreateShop < ActiveRecord::Migration[8.1]
  def change
    enable_extension "pgcrypto"
    create_enum :role, %w[user admin]
    create_table :authors, comment: "who writes" do |t|
      t.string :email, null: false, index: { unique: true }
      t.string :name, limit: 40
      t.enum :role, enum_type: :role, null: false, default: "user"
      t.text :tags, array: true, null: false, default: []
      t.jsonb :profile, null: false, default: {}
      t.references :boss, foreign_key: { to_table: :authors, on_delete: :nullify }
      t.integer :posts_count, null: false, default: 0
      t.timestamps
      t.index "lower(email)", name: "author_lower", unique: true
      t.index :profile, using: :gin
    end
    create_table :topics, id: :uuid do |t|
      t.string :name, null: false
    end
    create_table :posts do |t|
      t.references :author, null: false, foreign_key: { on_delete: :cascade }
      t.string :title, null: false
      t.integer :likes, null: false, default: 0
      t.decimal :price, precision: 10, scale: 2
      t.date :day
      t.datetime :at
      t.interval :took
      t.binary :raw
      t.int4range :ages
      t.inet :ip
      t.integer :lock_version, null: false, default: 0
      t.virtual :shout, type: :string, as: "upper(title)", stored: true
      t.check_constraint "likes >= 0", name: "likes_up"
      t.index [:author_id, :title], unique: true
      t.index [:likes], order: { likes: :desc }, where: "price IS NOT NULL", name: "liked"
    end
    create_table(:post_topics) { |t| t.references :post, null: false, foreign_key: true; t.references :topic, type: :uuid, null: false, foreign_key: true }
  end
end

class ChangeShop < ActiveRecord::Migration[8.1]
  def change
    add_column :topics, :rank, :integer, default: 7
    change_column_null :topics, :rank, false, 7
    rename_column :topics, :rank, :place
    add_index :topics, :place
    add_enum_value :role, "guest"
    reversible { |d| d.up { change_column :topics, :place, :bigint }; d.down { change_column :topics, :place, :integer } }
    add_unique_constraint :topics, [:name], name: "one_name", deferrable: :deferred
    change_column_default :authors, :name, from: nil, to: "?"
    change_table_comment :topics, from: nil, to: "about what"
  end
end

ActiveRecord::Base.connection.tap do |c|
  ActiveRecord::Base.connection_pool.schema_migration.create_table
  ActiveRecord::Base.connection_pool.internal_metadata.create_table
  [CreateShop, ChangeShop].each { |m| m.new.exec_migration(c, :up) }
  out = StringIO.new
  ActiveRecord::SchemaDumper.dump(ActiveRecord::Base.connection_pool, out)
  puts out.string
  say "columns", c.columns(:posts).map { |k| [k.name, k.sql_type, k.null, k.default, k.default_function] }
  say "foreign keys", c.foreign_keys(:authors).map { |f| [f.to_table, f.column, f.on_delete] }
  say "pk", [c.primary_key(:posts), c.pk_and_sequence_for(:posts)&.first]
  # What was dumped makes the same tables again.
  eval(out.string)
  again = StringIO.new
  ActiveRecord::SchemaDumper.dump(ActiveRecord::Base.connection_pool, again)
  say "same again", again.string == out.string
end

class Author < ActiveRecord::Base
  belongs_to :boss, class_name: "Author", optional: true
  has_many :posts, dependent: :destroy
  has_many :topics, -> { distinct }, through: :posts
  enum :role, { user: "user", admin: "admin" }
  validates :email, uniqueness: { case_sensitive: false }
  store_accessor :profile, :city
  scope :named, ->(s) { where("name ilike ?", "%#{sanitize_sql_like(s)}%") }
end
class Post < ActiveRecord::Base
  belongs_to :author, counter_cache: true
  has_many :post_topics, dependent: :delete_all
  has_many :topics, through: :post_topics
end
class Topic < ActiveRecord::Base; end
class PostTopic < ActiveRecord::Base; belongs_to :post; belongs_to :topic; end
at = Time.utc(2024, 2, 29, 12, 30, 0, 123456)
ActiveRecord::Base.record_timestamps = true

ann = Author.create!(email: "ann@x.org", name: "Ann", role: :admin, tags: ["a", "b c", "d\"e"], profile: { city: "Porto", n: [1, 2.5, nil] })
bob = Author.create!(email: "bob@x.org", boss: ann)
t = Topic.create!(id: "6f9619ff-8b86-4d01-b42d-00cf4fc964ff", name: "t")
one = ann.posts.create!(title: "One", likes: 3, price: "12.5", day: "2024-01-31", at:, took: 1.day + 90.seconds, raw: "\0\xff".b, ages: 1...5, ip: "10.0.0.0/8", topics: [t])
ann.posts.create!(title: "Two")
bob.posts.create!(title: "Three", likes: 9, topics: [t, Topic.new(name: "u")])
one.reload
say "read", [one.price, one.day, one.at, one.took, one.raw, one.ages, one.ip, one.shout, one.author.tags, one.author.city, one.author.role]
say "counter", Author.order(:id).pluck(:posts_count)
say "includes", Author.includes(posts: :topics).order(:id).map { |a| [a.email, a.posts.sort_by(&:id).map { |p| [p.title, p.topics.map(&:name).sort] }] }
say "eager", Author.eager_load(:posts).where(posts: { likes: 3.. }).order("posts.id").map(&:email)
say "through", ann.topics.pluck(:name)
say "scope", Author.named("AN").or(Author.where(email: %w[bob@x.org z])).order(:id).ids
say "missing", [Post.where.missing(:post_topics).pluck(:title), Author.where.not(name: "Ann").pluck(:name)]
say "array and json", [Author.where("tags @> ARRAY[?]", ["a"]).count, Author.where("profile->>'city' = ?", "Porto").pluck(Arel.sql("profile->'n'->>1"))]
say "numbers", [Post.sum(:likes), Post.average(:likes), Post.maximum(:price), Post.group(:author_id).order(:author_id).count, Post.group(:author_id).having("sum(likes) > 5").sum(:likes)]
say "select", Post.select("title, rank() over (partition by author_id order by likes desc) as r").order(:id).map { |p| [p.title, p.r] }
say "with", Post.with(hot: Post.where(likes: 5..)).joins("join hot on hot.id = posts.id").pluck("posts.title")
say "recursive", Author.with_recursive(tree: [Author.where(boss_id: nil), Author.joins("join tree on tree.id = authors.boss_id")]).from("tree as authors").order(:id).pluck(:email)
say "upsert", Author.upsert({ email: "bob@x.org", name: "Bob" }, unique_by: :email, returning: %w[id name]).rows
say "upsert all", Author.upsert_all([{ email: "bob@x.org", name: "Rob" }, { email: "cat@x.org", name: "Cat" }], unique_by: :email, update_only: [:name]).length
say "insert all", [Author.insert_all([{ email: "cat@x.org" }, { email: "dan@x.org" }]).length, Author.find_or_create_by!(email: "eve@x.org").id]
say "batches", Author.in_batches(of: 2).map(&:count)
say "update all", [Post.where(likes: 1..).update_all("likes = likes * 2"), Post.order(:id).pluck(:likes)]
say "order", Author.in_order_of(:email, %w[cat@x.org ann@x.org]).pluck(:email)
say "explain", Post.where(id: 1).explain.inspect.include?("Scan")
say "raw", ActiveRecord::Base.connection.exec_query("select $1::int + 1 as n, now() is not null as b, array[1,2] as a, 1.50::numeric as d", "SQL", [5]).to_a

fails("unique") { Author.new(email: "ann@x.org").save!(validate: false) }
fails("lower") { Author.new(email: "ANN@x.org").save!(validate: false) }
fails("validation") { Author.create!(email: "ANN@x.org") }
fails("foreign key") { Post.insert!({ author_id: 99, title: "x" }) }
fails("check") { one.update_columns(likes: -1) }
fails("not null") { Author.insert!({ name: "x" }) }
fails("too long") { Author.insert!({ email: "q", name: "x" * 41 }) }
fails("range") { Post.where(id: 1).update_all("likes = 3000000000") }
fails("stale") { a = Post.find(1); b = Post.find(1); a.update!(title: "Uno"); b.update!(title: "Eins") }
Author.transaction do
  ann.update!(name: "Anna")
  Author.transaction(requires_new: true) { Author.update_all(name: "x"); raise ActiveRecord::Rollback }
  say "inside", [Author.count, ann.with_lock { ann.name }, Author.lock("FOR UPDATE SKIP LOCKED").find(ann.id).name]
end
Author.transaction(isolation: :serializable) { say "isolation", ActiveRecord::Base.connection.select_value("show transaction_isolation") }
say "advisory", [ActiveRecord::Base.connection.get_advisory_lock(42), ActiveRecord::Base.connection.release_advisory_lock(42)]
say "destroy", [ann.destroy.destroyed?, Post.count, PostTopic.count, bob.reload.boss_id]
ActiveRecord::Base.connection.tap do |c|
  ChangeShop.new.exec_migration(c, :down) rescue say("down", $!.class.name)
  c.truncate_tables("authors", "posts", "topics", "post_topics")
  say "truncated", Author.create!(email: "z@x.org").id
  c.drop_table :post_topics
  say "tables", c.tables.sort
end
