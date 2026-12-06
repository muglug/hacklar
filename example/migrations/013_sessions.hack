namespace App\Migrations;

use namespace Hacklar;

function m_013_sessions(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_session_data (id CHAR(64) PRIMARY KEY, revision CHAR(32) NOT NULL, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
    )];
}
