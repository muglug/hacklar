namespace App\Migrations;
use namespace Lara;
function m_019_workflow_runs(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_runs (id CHAR(48) PRIMARY KEY, request_key CHAR(64) NOT NULL UNIQUE, name VARCHAR(160) NOT NULL, state VARCHAR(16) NOT NULL, resume_at BIGINT, last_error VARCHAR(255), updated_at BIGINT NOT NULL)',
    )];
}
