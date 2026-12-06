namespace App\Migrations;

use namespace Hacklar;

function m_012_form_flash(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_form_flash (id CHAR(64) PRIMARY KEY, page VARCHAR(255) NOT NULL, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
    )];
}
