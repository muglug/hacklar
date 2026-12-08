namespace Illuminate\Database\Schema;

/**
 * Laravel's index command. Its fluent modifiers are explicit methods; the
 * PostgreSQL and SQL Server ones (deferrable, initiallyImmediate, language,
 * nullsNotDistinct, online) are not ported.
 */
final class IndexDefinition extends \HackCompat\Database\SchemaCommand {
    public function algorithm(string $algorithm): this {
        $this->algorithm = $algorithm;
        return $this;
    }

}
