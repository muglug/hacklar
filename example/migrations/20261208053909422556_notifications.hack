namespace App\Migrations;

use namespace Hacklar;

// Laravel's notifications table, which the database notification channel
// writes and DatabaseNotification models read.
function m_20261208053909422556_notifications(
    Hacklar\Dialect $dialect,
): vec<Hacklar\Sql> {
    $base = Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS notifications (id CHAR(36) NOT NULL PRIMARY KEY, type VARCHAR(255) NOT NULL, notifiable_type VARCHAR(255) NOT NULL, notifiable_id BIGINT UNSIGNED NOT NULL, data TEXT NOT NULL, read_at TIMESTAMP NULL, created_at TIMESTAMP NULL, updated_at TIMESTAMP NULL',
    );
    if ($dialect === Hacklar\Dialect::MYSQL)
        return vec[
            $base->then(
                Hacklar\Sql::raw(
                    ', INDEX notifications_notifiable_type_notifiable_id_index (notifiable_type, notifiable_id))',
                ),
            ),
        ];
    return vec[
        $base->then(Hacklar\Sql::raw(')')),
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS notifications_notifiable_type_notifiable_id_index ON notifications (notifiable_type, notifiable_id)',
        ),
    ];
}
