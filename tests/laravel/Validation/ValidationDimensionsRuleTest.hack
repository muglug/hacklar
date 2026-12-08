namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Testing\FileFactory;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\Dimensions;

/**
 * Port of laravel/framework tests/Validation/ValidationDimensionsRuleTest.php.
 *
 * Laravel's UploadedFile::fake() returns a FileFactory, so the message test
 * validates a FileFactory directly. Nothing is left out.
 */
final class ValidationDimensionsRuleTest extends TestCase {
    public function testItCorrectlyFormatsAStringVersionOfTheRule(): void {
        $rule = new Dimensions(dict['min_width' => 100, 'min_height' => 100]);

        self::assertSame(
            'dimensions:min_width=100,min_height=100',
            $rule->__toString(),
        );

        $rule = Rule::dimensions()->width(200)->height(100);

        self::assertSame(
            'dimensions:width=200,height=100',
            $rule->__toString(),
        );

        $rule =
            Rule::dimensions()->maxWidth(1000)->maxHeight(500)->ratio(3 / 2);

        self::assertSame(
            'dimensions:max_width=1000,max_height=500,ratio=1.5',
            $rule->__toString(),
        );

        $rule = new Dimensions(dict['ratio' => '2/3']);

        self::assertSame('dimensions:ratio=2/3', $rule->__toString());

        $rule = Rule::dimensions()->minWidth(300)->minHeight(400);

        self::assertSame(
            'dimensions:min_width=300,min_height=400',
            $rule->__toString(),
        );

        $rule = Rule::dimensions()
            ->when(true, ($rule, $_) ==> $rule->height('100'))
            ->unless(true, ($rule, $_) ==> $rule->width('200'));
        self::assertSame('dimensions:height=100', $rule->__toString());

        $rule = Rule::dimensions()
            ->minRatio(1 / 2)
            ->maxRatio(1 / 3);
        self::assertSame(
            'dimensions:min_ratio=0.5,max_ratio=0.33333333333333',
            $rule->__toString(),
        );

        $rule = Rule::dimensions()
            ->ratioBetween(1 / 2, 1 / 3);
        self::assertSame(
            'dimensions:min_ratio=0.5,max_ratio=0.33333333333333',
            $rule->__toString(),
        );
    }

    public function testItCorrectlyFormatsWithSpecialValues(): void {
        $rule = new Dimensions();

        self::assertSame('dimensions:', $rule->__toString());

        $rule = Rule::dimensions()->width(-100)->height(-200);

        self::assertSame(
            'dimensions:width=-100,height=-200',
            $rule->__toString(),
        );

        $rule = Rule::dimensions()->width('300')->height('400');

        self::assertSame(
            'dimensions:width=300,height=400',
            $rule->__toString(),
        );
    }

    public function testDimensionsRuleMaintainsCorrectOrder(): void {
        $rule = Rule::dimensions()->minWidth(100)->width(200)->maxWidth(300);

        self::assertSame(
            'dimensions:min_width=100,width=200,max_width=300',
            $rule->__toString(),
        );
    }

    public function testOverridingValues(): void {
        $rule = Rule::dimensions()->width(100)->width(500);

        self::assertSame('dimensions:width=500', $rule->__toString());
    }

    public function testRatioBetweenOverridesMinAndMaxRatio(): void {
        $rule = Rule::dimensions()
            ->minRatio(0.5)
            ->maxRatio(2.0)
            ->ratioBetween(1, 1.5);

        self::assertSame(
            'dimensions:min_ratio=1,max_ratio=1.5',
            $rule->__toString(),
        );
    }

    public function testGeneratesTheCorrectValidationMessages(): void {
        $rule = Rule::dimensions()
            ->width(100)
            ->height(100)
            ->ratioBetween(1 / 2, 2 / 5);

        $trans = new Translator(new ArrayLoader(), 'en');

        $image = new FileFactory();

        $validator = new Validator(
            $trans,
            dict['image' => $image],
            dict['image' => $rule],
        );

        self::assertSame(
            $trans->get(
                'validation.dimensions',
                dict[
                    'width' => 100,
                    'height' => 100,
                    'min_ratio' => 0.5,
                    'max_ratio' => 0.4,
                ],
            ),
            $validator->errors()->first('image'),
        );

        $validator = new Validator(
            $trans,
            dict['image' => $image],
            dict['image' => vec[$rule]],
        );

        self::assertSame(
            $trans->get(
                'validation.dimensions',
                dict[
                    'width' => 100,
                    'height' => 100,
                    'min_ratio' => 0.5,
                    'max_ratio' => 0.4,
                ],
            ),
            $validator->errors()->first('image'),
        );
    }
}

<<__EntryPoint>>
async function laravel_validation_dimensions_rule_test(): Awaitable<void> {
    await (new ValidationDimensionsRuleTest())->run();
}
