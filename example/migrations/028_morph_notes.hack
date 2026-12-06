namespace App\Migrations;

use namespace Hacklar;

function m_028_morph_notes(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    $base = Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS notes (id BIGINT NOT NULL PRIMARY KEY, body VARCHAR(255) NOT NULL, subject_type VARCHAR(40), subject_id BIGINT, CHECK ((subject_type IS NULL) = (subject_id IS NULL))',
    );
    if ($dialect === Hacklar\Dialect::MYSQL)
        return vec[
            $base->then(
                Hacklar\Sql::raw(
                    ', INDEX notes_subject (subject_type, subject_id))',
                ),
            ),
        ];
    return vec[
        $base->then(Hacklar\Sql::raw(')')),
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS notes_subject ON notes (subject_type, subject_id)',
        ),
    ];
}
