namespace App\Migrations;

use namespace Lara;

function m_011_queue_outbox(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_queue_outbox (id CHAR(48) PRIMARY KEY, name VARCHAR(160) NOT NULL, payload TEXT NOT NULL, available BIGINT NOT NULL, attempts INTEGER NOT NULL)',
    )];
}
