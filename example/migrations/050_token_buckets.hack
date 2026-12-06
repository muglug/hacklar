namespace App\Migrations;

use namespace Lara;

function m_050_token_buckets(Lara\Dialect $dialect): vec<Lara\Sql> {
    $buckets = Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_token_buckets (id CHAR(64) PRIMARY KEY, credits TEXT NOT NULL, updated_at BIGINT NOT NULL, expires_at BIGINT NOT NULL',
    );
    if ($dialect === Lara\Dialect::MYSQL) {
        return vec[
            $buckets->then(
                Lara\Sql::raw(
                    ', INDEX lara_token_buckets_expiry (expires_at))',
                ),
            ),
        ];
    }
    return vec[
        $buckets->then(Lara\Sql::raw(')')),
        Lara\Sql::raw(
            'CREATE INDEX IF NOT EXISTS lara_token_buckets_expiry ON lara_token_buckets (expires_at)',
        ),
    ];
}
