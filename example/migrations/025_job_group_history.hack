namespace App\Migrations;

use namespace Lara;
function m_025_job_group_history(Lara\Dialect $dialect): vec<Lara\Sql> {
    $now = $dialect === Lara\Dialect::MYSQL
        ? Lara\Sql::raw('UNIX_TIMESTAMP()')
        : Lara\Sql::raw("CAST(strftime('%%s', 'now') AS INTEGER)");
    return vec[
        Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_job_group_history (id CHAR(48) PRIMARY KEY, touched BIGINT NOT NULL, finished INTEGER NOT NULL, completion_job VARCHAR(160), completion_payload MEDIUMTEXT)',
        ),
        Lara\Sql::raw(
            'INSERT INTO lara_job_group_history (id,touched,finished) SELECT g.id, ',
        )->then($now)
            ->then(Lara\Sql::raw(
                ', CASE WHEN g.cancelled = 0 AND NOT EXISTS (SELECT 1 FROM lara_job_items i WHERE i.group_id = g.id AND i.completed = 0) THEN 1 ELSE 0 END FROM lara_job_groups g WHERE NOT EXISTS (SELECT 1 FROM lara_job_group_history h WHERE h.id = g.id)',
            )),
    ];
}
