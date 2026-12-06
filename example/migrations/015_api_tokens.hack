namespace App\Migrations;
use namespace Lara;
function m_015_api_tokens(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_api_tokens (id CHAR(32) PRIMARY KEY, digest CHAR(64) NOT NULL UNIQUE, principal TEXT NOT NULL, expires BIGINT NOT NULL)',
    )];
}
