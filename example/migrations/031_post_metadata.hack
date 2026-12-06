namespace App\Migrations;

use namespace Hacklar;

function m_031_post_metadata(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    if ($dialect === Hacklar\Dialect::MYSQL)
        return
            vec[Hacklar\Sql::raw('ALTER TABLE posts ADD COLUMN metadata JSON')];
    return vec[Hacklar\Sql::raw(
        'ALTER TABLE posts ADD COLUMN metadata JSON CHECK (metadata IS NULL OR JSON_VALID(metadata))',
    )];
}
