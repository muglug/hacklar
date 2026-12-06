namespace App\Migrations;

use namespace Lara;

function m_033_workflow_steps(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw(
            'ALTER TABLE lara_workflow_runs ADD COLUMN retry_count INTEGER NOT NULL DEFAULT 0',
        ),
        Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_workflow_steps (run_id CHAR(48) NOT NULL, step_id CHAR(64) NOT NULL, name MEDIUMTEXT NOT NULL, kind VARCHAR(20) NOT NULL, generation INTEGER NOT NULL, attempts INTEGER NOT NULL, status VARCHAR(16) NOT NULL, started_at BIGINT NOT NULL, updated_at BIGINT NOT NULL, resume_at BIGINT, error MEDIUMTEXT, PRIMARY KEY (run_id,step_id), FOREIGN KEY (run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE)',
        ),
    ];
}
