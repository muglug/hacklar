namespace Illuminate\Database\Schema;

use namespace HH\Lib\{Dict, Vec};

/**
 * Laravel's foreign key command, with its fluent modifiers as explicit
 * methods. The PostgreSQL-only deferrable and initiallyImmediate are
 * stored on SchemaCommand and ignored by the SQLite and MySQL grammars.
 * Actions are written as SQL keywords, so onDelete() and
 * onUpdate() accept cascade, restrict, set null, set default and no action.
 */
final class ForeignKeyDefinition extends \HackCompat\Database\SchemaCommand {
    public vec<string> $references = vec[];
    public ?string $on = null;
    public ?string $onDelete = null;
    public ?string $onUpdate = null;

    <<__Override>>
    protected function typedAttributes()[]: dict<string, mixed> {
        return parent::typedAttributes()
            |> Dict\merge($$, self::presentAttributes(dict[
                'references' => $this->references,
                'on' => $this->on,
                'onDelete' => $this->onDelete,
                'onUpdate' => $this->onUpdate,
            ]));
    }

    <<__Override>>
    protected function setTypedAttribute(string $key, mixed $value): bool {
        switch ($key) {
            case 'references':
                $this->references = $value is null
                    ? vec[]
                    : (
                        $value is string
                            ? vec[$value]
                            : Vec\map(
                                $value as Traversable<_>,
                                $c ==> $c as string,
                            )
                    );
                return true;
            case 'on':
                $this->on = $value as ?string;
                return true;
            case 'onDelete':
                $this->onDelete = $value as ?string;
                return true;
            case 'onUpdate':
                $this->onUpdate = $value as ?string;
                return true;
            default:
                return parent::setTypedAttribute($key, $value);
        }
    }

    public function references(
        \HackCompat\Database\SchemaColumns $columns,
    ): this {
        $this->references = $columns is string ? vec[$columns] : $columns;
        return $this;
    }

    public function on(string $table): this {
        $this->on = $table;
        return $this;
    }

    public function onDelete(string $action): this {
        $this->onDelete = $action;
        return $this;
    }

    public function onUpdate(string $action): this {
        $this->onUpdate = $action;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function cascadeOnUpdate(): this {
        return $this->onUpdate('cascade');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function restrictOnUpdate(): this {
        return $this->onUpdate('restrict');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function nullOnUpdate(): this {
        return $this->onUpdate('set null');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function noActionOnUpdate(): this {
        return $this->onUpdate('no action');
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function cascadeOnDelete(): this {
        return $this->onDelete('cascade');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function restrictOnDelete(): this {
        return $this->onDelete('restrict');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function nullOnDelete(): this {
        return $this->onDelete('set null');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function noActionOnDelete(): this {
        return $this->onDelete('no action');
    }
}
