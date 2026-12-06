namespace App\Migrations;

use namespace Lara;

function m_045_job_group_order(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN chain_order BIGINT',
        ),
    ];
}
