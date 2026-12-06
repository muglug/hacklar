namespace App\Migrations;

use namespace Hacklar;

function m_038_job_group_failures(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN allow_failures INTEGER',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN failure MEDIUMTEXT',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_group_history ADD COLUMN caught INTEGER NOT NULL DEFAULT 0',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_group_history ADD COLUMN failure_callbacks MEDIUMTEXT',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_group_history ADD COLUMN final_callbacks MEDIUMTEXT',
        ),
    ];
}
