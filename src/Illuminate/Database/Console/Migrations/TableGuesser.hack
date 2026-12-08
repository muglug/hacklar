namespace Illuminate\Database\Console\Migrations;

use namespace HH\Lib\Regex;

// Guesses a migration's table, and whether it creates it, from its name.
final class TableGuesser {
    const vec<string> CREATE_PATTERNS = vec[
        '/^create_(\w+)_table$/',
        '/^create_(\w+)$/',
    ];

    const vec<string> CHANGE_PATTERNS = vec[
        '/.+_(to|from|in)_(\w+)_table$/',
        '/.+_(to|from|in)_(\w+)$/',
    ];

    // The table and whether the migration creates it, or null. The
    // patterns are the constants' patterns as checked regex literals.
    public static function guess(string $migration): ?(string, bool) {
        foreach (
            vec[re'/^create_(\w+)_table$/', re'/^create_(\w+)$/'] as $pattern
        ) {
            $match = Regex\first_match($migration, $pattern);
            if ($match is nonnull) return tuple($match[1], true);
        }
        foreach (
            vec[
                re'/.+_(to|from|in)_(\w+)_table$/',
                re'/.+_(to|from|in)_(\w+)$/',
            ] as $pattern
        ) {
            $match = Regex\first_match($migration, $pattern);
            if ($match is nonnull) return tuple($match[2], false);
        }
        return null;
    }
}
