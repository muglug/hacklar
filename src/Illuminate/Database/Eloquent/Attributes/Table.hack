namespace Illuminate\Database\Eloquent\Attributes;

// The key is a column name, or false for a model without a primary key,
// as in Laravel's string|false|null.
case type TableKey = null | string | bool;

final class Table implements \HH\ClassAttribute {
    public function __construct(
        public ?string $name = null,
        public TableKey $key = null,
        public ?string $keyType = null,
        public ?bool $incrementing = null,
        public ?bool $timestamps = null,
        public ?string $dateFormat = null,
    )[] {}
}
