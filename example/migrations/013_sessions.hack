namespace App\Migrations;

use namespace Lara;

function m_013_sessions(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_session_data (id CHAR(64) PRIMARY KEY, revision CHAR(32) NOT NULL, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
    )];
}
