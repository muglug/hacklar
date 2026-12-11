namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Validation\Rules\Exists;

/**
 * Port of laravel/framework tests/Validation/ValidationExistsRuleTest.php.
 *
 * Only the rule-string cases are ported. Left out:
 * - the Eloquent model class string cases of
 *   testItCorrectlyFormatsAStringVersionOfTheRule (User, UserWithPrefixedTable,
 *   UserWithConnection, NoTableNameModel,
 *   ClassWithRequiredConstructorParameters), as tables are named directly:
 *   resolving a model class string needs construction by name;
 * - every case that runs the rule against a database
 *   (testItChoosesValidRecordsUsingWhereInRule,
 *   testItChoosesValidRecordsUsingWhereNotInRule,
 *   testItChoosesValidRecordsUsingConditionalModifiers,
 *   testItChoosesValidRecordsUsingWhereNotInAndWhereNotInRulesTogether,
 *   testItChoosesValidRecordsUsingWhereNotRule,
 *   testItAppliesEveryWhereNotOnTheSameColumn,
 *   testStringRuleAppliesEveryConditionOnTheSameColumn,
 *   testWhereComparesValuesLiterally, testItIsAPartOfListRules), as the
 *   presence verifier is asynchronous and the synchronous passes() does not
 *   run the exists rule: it runs through the awaited
 *   Validator::validateExists(), which takes an executor and does not read
 *   rule objects' where clauses.
 */
final class ValidationExistsRuleTest extends TestCase {
    public function testItCorrectlyFormatsAStringVersionOfTheRule(): void {
        $rule = new Exists('table');
        $rule->where('foo', 'bar');
        self::assertSame('exists:table,NULL,foo,"bar"', $rule->__toString());

        $rule = new Exists('table', 'column');
        $rule->where('foo', 'bar');
        self::assertSame('exists:table,column,foo,"bar"', $rule->__toString());
    }

    public function testItIgnoresSoftDeletes(): void {
        $rule = new Exists('table');
        $rule->withoutTrashed();
        self::assertSame(
            'exists:table,NULL,deleted_at,"NULL"',
            $rule->__toString(),
        );

        $rule = new Exists('table');
        $rule->withoutTrashed('softdeleted_at');
        self::assertSame(
            'exists:table,NULL,softdeleted_at,"NULL"',
            $rule->__toString(),
        );
    }

    public function testItOnlyTrashedSoftDeletes(): void {
        $rule = new Exists('table');
        $rule->onlyTrashed();
        self::assertSame(
            'exists:table,NULL,deleted_at,"NOT_NULL"',
            $rule->__toString(),
        );

        $rule = new Exists('table');
        $rule->onlyTrashed('softdeleted_at');
        self::assertSame(
            'exists:table,NULL,softdeleted_at,"NOT_NULL"',
            $rule->__toString(),
        );
    }
}

<<__EntryPoint>>
async function laravel_validation_exists_rule_test(): Awaitable<void> {
    await (new ValidationExistsRuleTest())->run();
}
