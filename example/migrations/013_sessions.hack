namespace App\Migrations;

use namespace Hacklar;

// Laravel's sessions table.
function m_013_sessions(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    return vec[
        $dialect === Hacklar\Dialect::MYSQL
            ? Hacklar\Sql::raw(
                'CREATE TABLE IF NOT EXISTS lara_session_data (id VARCHAR(255) PRIMARY KEY, user_id VARCHAR(255), ip_address VARCHAR(45), user_agent TEXT, payload LONGTEXT NOT NULL, last_activity BIGINT NOT NULL)',
            )
            : Hacklar\Sql::raw(
                'CREATE TABLE IF NOT EXISTS lara_session_data (id VARCHAR(255) PRIMARY KEY, user_id VARCHAR(255), ip_address VARCHAR(45), user_agent TEXT, payload TEXT NOT NULL, last_activity BIGINT NOT NULL)',
            ),
    ];
}
