namespace App\Migrations;

use namespace Hacklar;

function m_046_job_continuations(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_job_continuations (id CHAR(64) PRIMARY KEY, owner CHAR(48) NOT NULL)',
    )];
}
