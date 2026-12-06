namespace App\Migrations;

use namespace Lara;

function m_028_morph_notes(Lara\Dialect $dialect): vec<Lara\Sql> {
    $base = Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS notes (id BIGINT NOT NULL PRIMARY KEY, body VARCHAR(255) NOT NULL, subject_type VARCHAR(40), subject_id BIGINT, CHECK ((subject_type IS NULL) = (subject_id IS NULL))',
    );
    if ($dialect === Lara\Dialect::MYSQL)
        return vec[
            $base->then(
                Lara\Sql::raw(
                    ', INDEX notes_subject (subject_type, subject_id))',
                ),
            ),
        ];
    return vec[
        $base->then(Lara\Sql::raw(')')),
        Lara\Sql::raw(
            'CREATE INDEX IF NOT EXISTS notes_subject ON notes (subject_type, subject_id)',
        ),
    ];
}
