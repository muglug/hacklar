namespace HackCompat\Database;

// A pivot filter's column: a pivot column name, or a raw expression over
// the pivot table, as Laravel's string|Expression column.
case type PivotColumn = string
    | \Illuminate\Contracts\Database\Query\Expression;
