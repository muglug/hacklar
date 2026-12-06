namespace App\Migrations;

use namespace Lara;
function m_014_sqs_jobs(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_sqs_jobs (id CHAR(48) PRIMARY KEY, scope CHAR(64) NOT NULL, name VARCHAR(160) NOT NULL, payload MEDIUMTEXT NOT NULL, available BIGINT NOT NULL, attempts INTEGER NOT NULL)',
        ),
        Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_sqs_payloads (id CHAR(64) PRIMARY KEY, contents MEDIUMTEXT NOT NULL, expires BIGINT NOT NULL)',
        ),
    ];
}
