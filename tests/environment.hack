namespace Hacklar\Test;

use namespace Hacklar;

<<__EntryPoint>>
function environment_test(): void {
    $path = \tempnam(\sys_get_temp_dir() as string, 'lara-env') as string;
    try {
        \putenv('LARA_TEST_EXISTING=server');
        \file_put_contents($path, <<<'ENV'
# Comments and export syntax
export LARA_TEST_EXISTING=file
LARA_TEST_N=42
LARA_TEST_FLAG=yes
LARA_TEST_TEXT="${LARA_TEST_EXISTING} ${LARA_TEST_N}\nend" # comment
LARA_TEST_LITERAL='${LARA_TEST_N}'
LARA_TEST_FRAGMENT=part#name # ignored
ENV
        );
        \Illuminate\Support\Env::load($path);
        invariant(
            \Illuminate\Support\Env::integer('LARA_TEST_N', 0) === 42 &&
                \Illuminate\Support\Env::flag('LARA_TEST_FLAG', false),
            'Typed configuration',
        );
        invariant(
            \getenv('LARA_TEST_TEXT') === "server 42\nend" &&
                \Illuminate\Support\Env::get('LARA_TEST_LITERAL', '') ===
                    '${LARA_TEST_N}' &&
                \Illuminate\Support\Env::get('LARA_TEST_FRAGMENT', '') ===
                    'part#name',
            'Environment precedence, escapes, comments and interpolation',
        );
        \file_put_contents($path, "LARA_TEST_PARTIAL=value\nINVALID ENTRY");
        try {
            \Illuminate\Support\Env::load($path);
            throw new \LogicException('Malformed file accepted');
        } catch (\HH\InvariantException $_) {
        }
        invariant(
            !(\getenv('LARA_TEST_PARTIAL') is string),
            'Invalid file applied no settings',
        );
    } finally {
        \unlink($path);
    }
}
