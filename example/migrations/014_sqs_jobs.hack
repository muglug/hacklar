namespace App\Migrations;

use namespace Hacklar;
function m_014_sqs_jobs(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_sqs_jobs (id CHAR(48) PRIMARY KEY, scope CHAR(64) NOT NULL, name VARCHAR(160) NOT NULL, payload MEDIUMTEXT NOT NULL, available BIGINT NOT NULL, attempts INTEGER NOT NULL)',
        ),
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_sqs_payloads (id CHAR(64) PRIMARY KEY, contents MEDIUMTEXT NOT NULL, expires BIGINT NOT NULL)',
        ),
    ];
}
