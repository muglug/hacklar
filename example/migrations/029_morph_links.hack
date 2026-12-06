namespace App\Migrations;

use namespace Hacklar;

function m_029_morph_links(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    $base = Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS note_links (note_id BIGINT NOT NULL, linked_type VARCHAR(40) NOT NULL, linked_id BIGINT NOT NULL, PRIMARY KEY (note_id, linked_type, linked_id), FOREIGN KEY (note_id) REFERENCES notes(id) ON DELETE CASCADE',
    );
    if ($dialect === Hacklar\Dialect::MYSQL)
        return vec[
            $base->then(
                Hacklar\Sql::raw(
                    ', INDEX note_links_parent (linked_type, linked_id))',
                ),
            ),
        ];
    return vec[
        $base->then(Hacklar\Sql::raw(')')),
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS note_links_parent ON note_links (linked_type, linked_id)',
        ),
    ];
}
