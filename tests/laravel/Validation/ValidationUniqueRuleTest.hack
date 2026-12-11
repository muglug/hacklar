namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Validation\Rules\Unique;

/**
 * Port of laravel/framework tests/Validation/ValidationUniqueRuleTest.php.
 *
 * Only the rule-string cases are ported; when()/unless() callbacks take the
 * rule and the condition value. Left out:
 * - the Eloquent model cases of testItCorrectlyFormatsAStringVersionOfTheRule
 *   (EloquentModelStub, NoTableName, ClassWithNonEmptyConstructor,
 *   PrefixedTableEloquentModelStub, EloquentModelWithConnection class
 *   strings, and ignore($model)), as tables are named directly (model
 *   classes cannot be constructed by name). ignoreModel() takes the model;
 *   testItHandlesNullPrimaryKeyInIgnoreModel uses the users model with a
 *   null id. The when()/unless() case runs against the 'table' table
 *   instead of EloquentModelStub;
 * - the cases that run the rule against a database
 *   (testItValidatesUniqueRuleWithBooleanWhere,
 *   testItComparesWhereValuesLiterally,
 *   testItValidatesUniqueRuleWithWhereInAndWhereNotIn), as there is no
 *   DatabasePresenceVerifier: the Validator runs unique asynchronously
 *   through Validator::validateUnique(), which takes an executor and does
 *   not read rule objects' where clauses.
 */
final class ValidationUniqueRuleTest extends TestCase {
    public async function testItHandlesNullPrimaryKeyInIgnoreModel(
    ): Awaitable<void> {
        $db = await \App\connect(null, ':memory:');
        $model = new \App\Models\Users($db);

        $rule = new Unique('table', 'column');
        $rule->ignoreModel($model);
        $rule->where('foo', 'bar');
        self::assertSame(
            'unique:table,column,NULL,id,foo,"bar"',
            $rule->__toString(),
        );

        $model->setRawAttributes(dict['id' => 5]);
        $rule = new Unique('table', 'column');
        $rule->ignoreModel($model, 'id');
        self::assertSame(
            (new Unique('table', 'column'))->ignore('5', 'id')->__toString(),
            $rule->__toString(),
        );
        await $db->close();
    }

    public function testItCorrectlyFormatsAStringVersionOfTheRule(): void {
        $rule = new Unique('table');
        $rule->where('foo', 'bar');
        self::assertSame(
            'unique:table,NULL,NULL,id,foo,"bar"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->ignore('Taylor, Otwell', 'id_column');
        $rule->where('foo', 'bar');
        self::assertSame(
            'unique:table,column,"Taylor, Otwell",id_column,foo,"bar"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->where('foo', 'bar');
        $rule->when(
            true,
            ($rule, $_) ==> $rule->ignore('Taylor, Otwell', 'id_column'),
        );
        $rule->unless(
            true,
            ($rule, $_) ==> $rule->ignore('Chris', 'id_column'),
        );
        self::assertSame(
            'unique:table,column,"Taylor, Otwell",id_column,foo,"bar"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->ignore('Taylor, Otwell"\'..-"', 'id_column');
        $rule->where('foo', 'bar');
        self::assertSame(
            'unique:table,column,"Taylor, Otwell\"\\\'..-\"",id_column,foo,"bar"',
            $rule->__toString(),
        );
        self::assertSame(
            'Taylor, Otwell"\'..-"',
            \stripslashes(
                \str_getcsv(
                    'table,column,"Taylor, Otwell\"\\\'..-\"",id_column,foo,"bar"',
                    ',',
                    '"',
                    '\\',
                )[2] as string,
            ),
        );
        self::assertSame(
            'id_column',
            \stripslashes(
                \str_getcsv(
                    'table,column,"Taylor, Otwell\"\\\'..-\"",id_column,foo,"bar"',
                    ',',
                    '"',
                    '\\',
                )[3] as string,
            ),
        );

        $rule = new Unique('table', 'column');
        $rule->ignore(null, 'id_column');
        $rule->where('foo', 'bar');
        self::assertSame(
            'unique:table,column,NULL,id_column,foo,"bar"',
            $rule->__toString(),
        );

        $rule = new Unique('table');
        $rule->where('foo', '"bar"');
        self::assertSame(
            'unique:table,NULL,NULL,id,foo,"""bar"""',
            $rule->__toString(),
        );
    }

    public function testItIgnoresSoftDeletes(): void {
        $rule = new Unique('table');
        $rule->withoutTrashed();
        self::assertSame(
            'unique:table,NULL,NULL,id,deleted_at,"NULL"',
            $rule->__toString(),
        );

        $rule = new Unique('table');
        $rule->withoutTrashed('softdeleted_at');
        self::assertSame(
            'unique:table,NULL,NULL,id,softdeleted_at,"NULL"',
            $rule->__toString(),
        );
    }

    public function testItOnlyTrashedSoftDeletes(): void {
        $rule = new Unique('table');
        $rule->onlyTrashed();
        self::assertSame(
            'unique:table,NULL,NULL,id,deleted_at,"NOT_NULL"',
            $rule->__toString(),
        );

        $rule = new Unique('table');
        $rule->onlyTrashed('softdeleted_at');
        self::assertSame(
            'unique:table,NULL,NULL,id,softdeleted_at,"NOT_NULL"',
            $rule->__toString(),
        );
    }

    public function testItHandlesWhereWithSpecialValues(): void {
        $rule = new Unique('table', 'column');
        $rule->where('foo', null);
        self::assertSame(
            'unique:table,column,NULL,id,foo,"NULL"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->whereNot('foo', 'bar');
        self::assertSame(
            'unique:table,column,NULL,id,foo,"!bar"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->whereNull('foo');
        self::assertSame(
            'unique:table,column,NULL,id,foo,"NULL"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->whereNotNull('foo');
        self::assertSame(
            'unique:table,column,NULL,id,foo,"NOT_NULL"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->where('foo', 0);
        self::assertSame(
            'unique:table,column,NULL,id,foo,"0"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->where('foo', 0.13);
        self::assertSame(
            'unique:table,column,NULL,id,foo,"0.13"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->where('foo', true);
        self::assertSame(
            'unique:table,column,NULL,id,foo,"1"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->where('foo', false);
        self::assertSame(
            'unique:table,column,NULL,id,foo,"0"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->whereNot('foo', true);
        self::assertSame(
            'unique:table,column,NULL,id,foo,"!1"',
            $rule->__toString(),
        );

        $rule = new Unique('table', 'column');
        $rule->whereNot('foo', false);
        self::assertSame(
            'unique:table,column,NULL,id,foo,"!0"',
            $rule->__toString(),
        );
    }
}

<<__EntryPoint>>
async function laravel_validation_unique_rule_test(): Awaitable<void> {
    await (new ValidationUniqueRuleTest())->run();
}
