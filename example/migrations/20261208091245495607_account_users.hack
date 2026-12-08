namespace App\Migrations;

use namespace Hacklar;

/**
 * Reshapes the email-password accounts toward Laravel's users table:
 * lara_accounts keyed by its email, with password and email_verified_at
 * columns, and Laravel's password_reset_tokens table for the password
 * broker. The old table stored only a hash of each address, so its
 * accounts cannot be carried over; they are dropped with their pending
 * email changes.
 */
function m_20261208091245495607_account_users(
    Hacklar\Dialect $_dialect,
): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw('DROP TABLE IF EXISTS lara_account_email_changes'),
        Hacklar\Sql::raw('DROP TABLE IF EXISTS lara_accounts'),
        Hacklar\Sql::raw(
            'CREATE TABLE lara_accounts (email VARCHAR(254) NOT NULL PRIMARY KEY, password VARCHAR(255) NOT NULL, email_verified_at TIMESTAMP NULL, created_at TIMESTAMP NULL, updated_at TIMESTAMP NULL)',
        ),
        Hacklar\Sql::raw(
            'CREATE TABLE lara_account_email_changes (email VARCHAR(254) NOT NULL PRIMARY KEY, new_email VARCHAR(254) NOT NULL, token_hash CHAR(64) NOT NULL, expires BIGINT NOT NULL, FOREIGN KEY (email) REFERENCES lara_accounts(email) ON DELETE CASCADE)',
        ),
        Hacklar\Sql::raw(
            'CREATE TABLE password_reset_tokens (email VARCHAR(255) NOT NULL PRIMARY KEY, token VARCHAR(255) NOT NULL, created_at TIMESTAMP NULL)',
        ),
    ];
}

function m_20261208091245495607_account_users_down(
    Hacklar\Dialect $_dialect,
): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw('DROP TABLE IF EXISTS password_reset_tokens'),
        Hacklar\Sql::raw('DROP TABLE IF EXISTS lara_account_email_changes'),
        Hacklar\Sql::raw('DROP TABLE IF EXISTS lara_accounts'),
        Hacklar\Sql::raw(
            'CREATE TABLE lara_accounts (id CHAR(64) PRIMARY KEY, password_hash VARCHAR(255), token_hash CHAR(64), expires BIGINT)',
        ),
        Hacklar\Sql::raw(
            'CREATE TABLE lara_account_email_changes (id CHAR(64) PRIMARY KEY, email_hash CHAR(64) NOT NULL, token_hash CHAR(64) NOT NULL, expires BIGINT NOT NULL, FOREIGN KEY (id) REFERENCES lara_accounts(id) ON DELETE CASCADE)',
        ),
    ];
}
