namespace App\Migrations;

use namespace Lara;

function m_012_form_flash(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_form_flash (id CHAR(64) PRIMARY KEY, page VARCHAR(255) NOT NULL, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
    )];
}
