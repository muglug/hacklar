namespace HackCompat\Database;

// A pivot timestamp column for BelongsToMany::withTimestamps(): its name,
// or false to leave that timestamp out, as Laravel's string|null|false.
case type PivotTimestampColumn = string | bool;
