# activerecord-minipg

An Active Record adapter for [minipg](https://progrium.github.io/minipg/). minipg runs PostgreSQL from one binary, and each database is a `.pgdb` directory. With this adapter, a Rails app uses Postgres in development and test the same way it uses SQLite:

- You do not install or start a database server.
- Each database is a directory in `storage/`.
- When you delete the directory, the database is gone.

This is an early experiment. minipg itself is an early research prototype. Do not use either for data that you cannot recreate.

## Requirements

- Rails 8.0 or later.
- [minipg](https://github.com/progrium/minipg/releases) 0.3 or later, on the `PATH`.
- The `pg` gem, which needs libpq on the host.

The adapter is tested on Linux x86_64 with minipg's native backend, without KVM. It is not tested on macOS yet.

## Setup

Add the gem:

```ruby
gem "pg"
gem "activerecord-minipg", github: "gstark/activerecord-minipg"
```

Change `config/database.yml`:

```yaml
development:
  <<: *default
  adapter: minipg
  database: storage/development.pgdb

test:
  <<: *default
  adapter: minipg
  database: storage/test.pgdb
  server: owned
```

Then create the databases:

```sh
bin/rails db:prepare
```

Add `storage/*.pgdb` to `.gitignore`. Each `.pgdb` holds its superuser password in `minipg.toml`.

## How it works

- `database:` is a path to a `.pgdb` directory. A relative path starts at `Rails.root`.
- On each connect, the adapter asks minipg for the URL. If no server runs, the adapter starts one. Because of this, the adapter follows the server when its port changes.
- The adapter is a subclass of the PostgreSQL adapter, so all Postgres features in Rails work.

## Server modes

The `server:` key selects which process stops the server.

| Mode | Start | Stop |
|---|---|---|
| `shared` (default) | The first connection starts a minipg background server. | minipg stops it 60 seconds after the last client disconnects. Set `MINIPG_IDLE` to change this. |
| `owned` | The first connection starts `minipg serve` as a child process. If a server already runs, the adapter only connects. | The process that started the server stops it at exit. |

Use `shared` in development, where `bin/rails server`, the console and the tests use one server together. Use `owned` for test runs and CI, where nothing must stay running.

In `owned` mode:

- Forked processes, such as Puma workers and parallel test workers, never stop the server.
- If the owner process is killed with SIGKILL, the server stops by itself 60 seconds after the last client disconnects.
- If the owner exits while another process uses the server, Rails in the other process reconnects, and the adapter starts a new server.

## Database tasks

| Task | What it does |
|---|---|
| `db:create` | Runs `minipg init` on the path. |
| `db:drop` | Stops the server and deletes the `.pgdb` directory. |
| `db:purge`, `db:reset` | Drop and create the database inside the cluster. |
| `db:schema:dump` with `schema_format: :sql` | Uses the host's `pg_dump`. Not tested. |
| `bin/rails dbconsole` | Runs `minipg shell` on the `.pgdb`. |

Parallel tests do not make one `.pgdb` for each worker. Worker `n` gets the database `test_n` inside the cluster of `storage/test.pgdb`.

## Limits

- Delete a `.pgdb` with `bin/rails db:drop`. If you delete the directory while its server runs, the server keeps running.
- A cold server start takes about 2 seconds. The first `db:prepare` takes about 15 seconds, because `minipg init` runs for each database.
- minipg's native backend is about 2 times slower than native Postgres for one client. A new connection takes about 27 ms.
- Only the extensions in the `postgres:18-alpine` image work.

## Demo

`demo/` is a Rails 8.1 app with a scaffold. It uses the gem from this repository.

```sh
cd demo
bundle install
bin/rails db:prepare
bin/rails test
```

## License

MIT. See [LICENSE](LICENSE).
