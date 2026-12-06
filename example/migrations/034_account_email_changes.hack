namespace App\Migrations;

use namespace Hacklar;

function m_034_account_email_changes(
    Hacklar\Dialect $_dialect,
): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_account_email_changes (id CHAR(64) PRIMARY KEY, email_hash CHAR(64) NOT NULL, token_hash CHAR(64) NOT NULL, expires BIGINT NOT NULL, FOREIGN KEY (id) REFERENCES lara_accounts(id) ON DELETE CASCADE)',
    )];
}
