namespace HackCompat\Database;

// The related keys a pivot sync or toggle attached, detached and updated,
// as Laravel's sync() and toggle() return them.
type PivotChanges<T> = shape(
    'attached' => vec<T>,
    'detached' => vec<T>,
    'updated' => vec<T>,
);
