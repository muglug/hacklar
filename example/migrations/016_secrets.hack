namespace App\Migrations;
use namespace Hacklar;
function m_016_secrets(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS secrets (secret_key VARCHAR(190) PRIMARY KEY, contents MEDIUMTEXT NOT NULL, labels TEXT, metadata TEXT)',
    )];
}
