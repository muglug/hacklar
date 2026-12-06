namespace App\Migrations;

use namespace Hacklar;

function m_042_job_group_delivery(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN active_delivery CHAR(48)',
        ),
    ];
}
