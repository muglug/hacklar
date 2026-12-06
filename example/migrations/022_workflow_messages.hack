namespace App\Migrations;
use namespace Lara;
function m_022_workflow_messages(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_messages (inbox_id CHAR(64) NOT NULL, position_no BIGINT NOT NULL, request_key CHAR(64) NOT NULL, contents MEDIUMTEXT NOT NULL, received_at BIGINT NOT NULL, PRIMARY KEY(inbox_id,position_no), UNIQUE(inbox_id,request_key))',
    )];
}
