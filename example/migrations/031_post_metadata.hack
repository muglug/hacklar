namespace App\Migrations;

use namespace Lara;

function m_031_post_metadata(Lara\Dialect $dialect): vec<Lara\Sql> {
    if ($dialect === Lara\Dialect::MYSQL)
        return vec[Lara\Sql::raw('ALTER TABLE posts ADD COLUMN metadata JSON')];
    return vec[Lara\Sql::raw(
        'ALTER TABLE posts ADD COLUMN metadata JSON CHECK (metadata IS NULL OR JSON_VALID(metadata))',
    )];
}
