namespace App\Migrations;

use namespace Hacklar;

function m_050_token_buckets(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    $buckets = Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_token_buckets (id CHAR(64) PRIMARY KEY, credits TEXT NOT NULL, updated_at BIGINT NOT NULL, expires_at BIGINT NOT NULL',
    );
    if ($dialect === Hacklar\Dialect::MYSQL) {
        return vec[
            $buckets->then(
                Hacklar\Sql::raw(
                    ', INDEX lara_token_buckets_expiry (expires_at))',
                ),
            ),
        ];
    }
    return vec[
        $buckets->then(Hacklar\Sql::raw(')')),
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS lara_token_buckets_expiry ON lara_token_buckets (expires_at)',
        ),
    ];
}
