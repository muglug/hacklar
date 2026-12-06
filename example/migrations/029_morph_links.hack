namespace App\Migrations;

use namespace Lara;

function m_029_morph_links(Lara\Dialect $dialect): vec<Lara\Sql> {
    $base = Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS note_links (note_id BIGINT NOT NULL, linked_type VARCHAR(40) NOT NULL, linked_id BIGINT NOT NULL, PRIMARY KEY (note_id, linked_type, linked_id), FOREIGN KEY (note_id) REFERENCES notes(id) ON DELETE CASCADE',
    );
    if ($dialect === Lara\Dialect::MYSQL)
        return vec[
            $base->then(
                Lara\Sql::raw(
                    ', INDEX note_links_parent (linked_type, linked_id))',
                ),
            ),
        ];
    return vec[
        $base->then(Lara\Sql::raw(')')),
        Lara\Sql::raw(
            'CREATE INDEX IF NOT EXISTS note_links_parent ON note_links (linked_type, linked_id)',
        ),
    ];
}
