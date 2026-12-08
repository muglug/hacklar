namespace Illuminate\Database\Schema;

use namespace HH\Lib\Dict;

/**
 * Laravel's index command. Its fluent modifiers are explicit methods; the
 * PostgreSQL and SQL Server ones (deferrable, initiallyImmediate, language,
 * nullsNotDistinct, online) are stored for parity and ignored by the SQLite
 * and MySQL grammars, as Laravel's ignore them.
 */
final class IndexDefinition extends \HackCompat\Database\SchemaCommand {
    public ?string $language = null;
    public bool $nullsNotDistinct = false;
    public bool $online = false;

    <<__Override>>
    protected function typedAttributes()[]: dict<string, mixed> {
        return parent::typedAttributes()
            |> Dict\merge($$, self::presentAttributes(dict[
                'language' => $this->language,
                'nullsNotDistinct' => $this->nullsNotDistinct ?: null,
                'online' => $this->online ?: null,
            ]));
    }

    <<__Override>>
    protected function setTypedAttribute(string $key, mixed $value): bool {
        switch ($key) {
            case 'language':
                $this->language = $value as ?string;
                return true;
            case 'nullsNotDistinct':
                $this->nullsNotDistinct = $value as ?bool ?? false;
                return true;
            case 'online':
                $this->online = $value as ?bool ?? false;
                return true;
            default:
                return parent::setTypedAttribute($key, $value);
        }
    }

    public function algorithm(string $algorithm): this {
        $this->algorithm = $algorithm;
        return $this;
    }

    // A language for the full text index (PostgreSQL).
    public function language(string $language): this {
        $this->language = $language;
        return $this;
    }

    // Null values are not distinct in the unique index (PostgreSQL).
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function nullsNotDistinct(bool $value = true): this {
        $this->nullsNotDistinct = $value;
        return $this;
    }

    // Create the index without locking the table (PostgreSQL/SQL Server).
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function online(bool $value = true): this {
        $this->online = $value;
        return $this;
    }
}
