namespace App\Migrations;

use namespace Hacklar;

function m_051_session_metadata(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    if ($dialect === Hacklar\Dialect::MYSQL) {
        return vec[Hacklar\Sql::raw(
            'ALTER TABLE lara_session_data ADD COLUMN last_activity BIGINT, ADD COLUMN user_id VARCHAR(255), ADD COLUMN ip_address VARCHAR(45), ADD COLUMN user_agent TEXT',
        )];
    }
    return vec[
        Hacklar\Sql::raw(
            'ALTER TABLE lara_session_data ADD COLUMN last_activity BIGINT',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_session_data ADD COLUMN user_id VARCHAR(255)',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_session_data ADD COLUMN ip_address VARCHAR(45)',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_session_data ADD COLUMN user_agent TEXT',
        ),
    ];
}
