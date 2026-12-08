namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Access\Gate;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\Can;

/**
 * Port of laravel/framework tests/Validation/ValidationRuleCanTest.php.
 *
 * The gate is passed to the rule instead of being bound in the container
 * and reached through the Gate facade; its user is an identity string.
 * The upstream \App\Models\Company class string and stdClass model are a
 * named fixture class and its instance.
 */
final class ValidationRuleCanTest extends TestCase {
    private Gate<vec<mixed>> $gate;

    public function __construct() {
        $this->gate = self::makeGate();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->gate = self::makeGate();
    }

    public function testValidationFails(): void {
        $this->gate->define('update-company', ($_user, $arguments) ==> {
            self::assertSame(vec['1'], $arguments);

            return false;
        });

        $v = new Validator(
            self::translator(),
            dict['company' => '1'],
            dict['company' => new Can($this->gate, 'update-company')],
        );

        self::assertTrue($v->fails());
    }

    public function testValidationPasses(): void {
        $this->gate->define('update-company', ($_user, $arguments) ==> {
            self::assertCount(3, $arguments);
            self::assertEquals(
                ValidationRuleCanTestCompany::class,
                $arguments[0],
            );
            self::assertInstanceOf(
                ValidationRuleCanTestCompany::class,
                $arguments[1],
            );
            self::assertSame('1', $arguments[2]);

            return true;
        });

        $v = new Validator(
            self::translator(),
            dict['company' => '1'],
            dict[
                'company' => new Can(
                    $this->gate,
                    'update-company',
                    vec[
                        ValidationRuleCanTestCompany::class,
                        new ValidationRuleCanTestCompany(),
                    ],
                ),
            ],
        );

        self::assertTrue($v->passes());
    }

    public function testCustomMessageUsingDotNotationAndFqcnWorks(): void {
        $v = new Validator(
            self::translator(),
            dict[
                'company' => '1',
                'company_fqcn' => '1',
            ],
            dict[
                'company' => new Can(
                    $this->gate,
                    'update-company',
                    vec[
                        ValidationRuleCanTestCompany::class,
                        new ValidationRuleCanTestCompany(),
                    ],
                ),
                'company_fqcn' => Rule::can(
                    $this->gate,
                    'update-company',
                    ValidationRuleCanTestCompany::class,
                    new ValidationRuleCanTestCompany(),
                ),
            ],
            dict[
                'company.can' => 'You dont have permission (dot notation)',
                'company_fqcn.Illuminate\Validation\Rules\Can' =>
                    'You dont have permission (fqcn)',
            ],
        );

        self::assertTrue($v->fails());

        self::assertSame(
            vec[
                'You dont have permission (dot notation)',
                'You dont have permission (fqcn)',
            ],
            $v->messages()->all(),
        );
    }

    private static function makeGate(): Gate<vec<mixed>> {
        return new Gate(() ==> 'user');
    }

    private static function translator(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }
}

// The upstream \App\Models\Company model.
final class ValidationRuleCanTestCompany {}

<<__EntryPoint>>
async function laravel_validation_rule_can_test(): Awaitable<void> {
    await (new ValidationRuleCanTest())->run();
}
