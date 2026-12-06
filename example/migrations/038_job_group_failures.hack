namespace App\Migrations;

use namespace Lara;

function m_038_job_group_failures(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN allow_failures INTEGER',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN failure MEDIUMTEXT',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_group_history ADD COLUMN caught INTEGER NOT NULL DEFAULT 0',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_group_history ADD COLUMN failure_callbacks MEDIUMTEXT',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_group_history ADD COLUMN final_callbacks MEDIUMTEXT',
        ),
    ];
}
