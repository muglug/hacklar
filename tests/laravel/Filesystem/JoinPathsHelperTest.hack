namespace Hacklar\Test\Laravel\Filesystem;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use function Illuminate\Filesystem\join_paths;

/**
 * Port of laravel/framework tests/Filesystem/JoinPathsHelperTest.php.
 *
 * Left out: testItCanMergePathsForWindows (Windows only). In
 * unixDataProvider, the [] segment of the empty-segments row is dropped:
 * join_paths takes null, bool, int, string or a \StringishObject, and PHP
 * drops an empty array as empty(). The anonymous __toString classes are
 * JoinPathsStringable. The provider is an instance method returning rows.
 */
final class JoinPathsHelperTest extends TestCase {
    <<DataProvider('unixDataProvider')>>
    public function testItCanMergePathsForUnix(
        string $expected,
        string $given,
    ): void {
        self::assertSame($expected, $given);
    }

    public function unixDataProvider(): vec<vec<mixed>> {
        return vec[
            vec[
                'very/Basic/Functionality.php',
                join_paths('very', 'Basic', 'Functionality.php'),
            ],
            vec[
                'segments/get/ltrimed/by_directory/separator.php',
                join_paths(
                    'segments',
                    '/get/ltrimed',
                    '/by_directory/separator.php',
                ),
            ],
            vec[
                'only/\\os_separator\\/\\get_ltrimmed.php',
                join_paths('only', '\\os_separator\\', '\\get_ltrimmed.php'),
            ],
            vec[
                '/base_path//does_not/get_trimmed.php',
                join_paths('/base_path/', '/does_not', '/get_trimmed.php'),
            ],
            vec[
                'Empty/0/1/Segments/00/Get_removed.php',
                join_paths(
                    'Empty',
                    '',
                    '0',
                    null,
                    0,
                    false,
                    '1',
                    'Segments',
                    '00',
                    'Get_removed.php',
                ),
            ],
            vec['', join_paths(null, null, '')],
            vec['1/2/3', join_paths(1, 0, 2, 3)],
            vec[
                'app/objecty',
                join_paths('app', new JoinPathsStringable('objecty')),
            ],
            vec['app/0', join_paths('app', new JoinPathsStringable('0'))],
        ];
    }
}

// The upstream provider's anonymous classes with a __toString().
final class JoinPathsStringable implements \StringishObject {
    public function __construct(private string $value) {}

    public function __toString(): string {
        return $this->value;
    }
}

<<__EntryPoint>>
async function laravel_filesystem_join_paths_helper_test(): Awaitable<void> {
    await (new JoinPathsHelperTest())->run();
}
