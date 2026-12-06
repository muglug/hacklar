namespace App\Migrations;
use namespace Lara;
function m_016_secrets(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS secrets (secret_key VARCHAR(190) PRIMARY KEY, contents MEDIUMTEXT NOT NULL, labels TEXT, metadata TEXT)',
    )];
}
