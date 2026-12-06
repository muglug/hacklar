namespace App\Migrations;
use namespace Hacklar;
function m_023_job_debounce(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_job_debounce (id CHAR(64) PRIMARY KEY, generation CHAR(48) NOT NULL, started_at BIGINT NOT NULL)',
    )];
}
