namespace Lara;

function load_framework(): void {
  require_once __DIR__.'/src/database/LiteralString.hack';
  require_once __DIR__.'/src/database/Sql.hack';
  require_once __DIR__.'/src/database/Connection.hack';
  require_once __DIR__.'/src/database/Sqlite.hack';
  require_once __DIR__.'/src/database/Model.hack';
  require_once __DIR__.'/src/database/Migrations.hack';
  require_once __DIR__.'/src/foundation/Services.hack';
  require_once __DIR__.'/src/http/Http.hack';
}
