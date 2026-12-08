namespace HackCompat\Database;

// The aggregate functions Query\Builder::aggregate() takes; Laravel takes
// the function name as a string.
enum Aggregate: string {
    Count = 'count';
    Sum = 'sum';
    Avg = 'avg';
    Min = 'min';
    Max = 'max';
}
