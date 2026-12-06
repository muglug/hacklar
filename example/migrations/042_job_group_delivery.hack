namespace App\Migrations;

use namespace Lara;

function m_042_job_group_delivery(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN active_delivery CHAR(48)',
        ),
    ];
}
