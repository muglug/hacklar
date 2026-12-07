namespace Illuminate\Database\Query;

// An index hint for the query's table.
final class IndexHint {
    public function __construct(
        public \HackCompat\Database\IndexHintType $type,
        public string $index,
    ) {}
}
