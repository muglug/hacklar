namespace Illuminate\Validation\Rules;

use namespace HH\Lib\Str;

// Laravel's Illuminate\Validation\Rules\Unique. The Validator runs the
// unique rule asynchronously through Validator::validateUnique(); this
// class builds the rule and its string. ignore() takes the id to ignore;
// Laravel's ignoreModel() reads the key from a model by name and is not
// ported.
final class Unique implements \HackCompat\Validation\StringableRule {
    use \Illuminate\Support\Traits\Conditionable, DatabaseRule;

    // The ID that should be ignored.
    protected ?arraykey $ignore = null;

    // The name of the ID column.
    protected string $idColumn = 'id';

    // Ignore the given ID during the unique check.
    public function ignore(?arraykey $id, ?string $idColumn = null): this {
        $this->ignore = $id;
        $this->idColumn = $idColumn ?? 'id';

        return $this;
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        $ignore = $this->ignore;
        return Str\trim_right(
            Str\format(
                'unique:%s,%s,%s,%s,%s',
                $this->table,
                $this->column,
                $ignore is null ||
                $ignore === '' ||
                $ignore === 0 ||
                $ignore === '0'
                    ? 'NULL'
                    : '"'.\addslashes((string)$ignore).'"',
                $this->idColumn,
                $this->formatWheres(),
            ),
            ',',
        );
    }
}
