namespace App\Migrations;

use namespace Hacklar;

function m_045_job_group_order(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN chain_order BIGINT',
        ),
    ];
}
