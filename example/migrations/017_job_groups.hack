namespace App\Migrations;
use namespace Hacklar;
function m_017_job_groups(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_job_groups (id CHAR(48) PRIMARY KEY, mode VARCHAR(10) NOT NULL, cancelled INTEGER NOT NULL)',
        ),
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_job_items (group_id CHAR(48) NOT NULL, position_no INTEGER NOT NULL, name VARCHAR(160) NOT NULL, payload MEDIUMTEXT NOT NULL, completed INTEGER NOT NULL, has_error INTEGER NOT NULL, PRIMARY KEY (group_id, position_no))',
        ),
    ];
}
