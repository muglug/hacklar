namespace HackCompat\Database;

// One quoted string literal, or a comma-separated list of them.
case type QuotedStrings = string | vec<string>;

// A checked SQL fragment, or a raw expression that yields one.
case type SqlValue = \Hacklar\Sql
    | \Illuminate\Contracts\Database\Query\Expression;

// Laravel's column default: a scalar written as a quoted literal (a bool
// as '0' or '1'), or a raw expression written as is.
case type ColumnDefault = string
    | int
    | float
    | bool
    | \Illuminate\Contracts\Database\Query\Expression;

// Laravel's fluent column index modifiers: true for a generated name,
// false to drop the conventionally named index of a changed column, or an
// explicit index name.
case type IndexFlag = bool | string;

// Laravel's dropColumn() and the index methods take one column or several.
case type SchemaColumns = string | vec<string>;

// Laravel's generatedAs() identity modifier: true for the default sequence
// options, or the options as SQL.
case type GeneratedAs = bool
    | \Hacklar\Sql
    | \Illuminate\Contracts\Database\Query\Expression;
