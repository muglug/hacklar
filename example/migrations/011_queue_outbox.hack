namespace App\Migrations;

use namespace Hacklar;

function m_011_queue_outbox(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_queue_outbox (id CHAR(48) PRIMARY KEY, name VARCHAR(160) NOT NULL, payload TEXT NOT NULL, available BIGINT NOT NULL, attempts INTEGER NOT NULL)',
    )];
}
