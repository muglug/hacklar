namespace App\Migrations;
use namespace Hacklar;
function m_015_api_tokens(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_api_tokens (id CHAR(32) PRIMARY KEY, digest CHAR(64) NOT NULL UNIQUE, principal TEXT NOT NULL, expires BIGINT NOT NULL)',
    )];
}
