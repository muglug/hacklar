namespace Illuminate\Validation\Rules;

use namespace HH\Lib\Str;

// Laravel's Illuminate\Validation\Rules\Unique. The Validator runs the
// unique rule asynchronously through Validator::validateUnique(); this
// class builds the rule and its string. ignore() takes the id to ignore;
// ignoreModel() reads it from the model's attributes.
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

    // Ignore the given model during the unique check: its key, or the
    // given column's attribute.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function ignoreModel<TFields, TInsert, TUpdate, TModel, TRelations>(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
        ?string $idColumn = null,
    ): this {
        $this->idColumn = $idColumn ?? $model->getKeyName();
        $value = $model->getAttributes()[$this->idColumn] ?? null;
        $this->ignore = $value is null ? null : (string)$value;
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
