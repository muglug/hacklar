namespace App\Migrations;
use namespace Lara;
function m_023_job_debounce(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_job_debounce (id CHAR(64) PRIMARY KEY, generation CHAR(48) NOT NULL, started_at BIGINT NOT NULL)',
    )];
}
