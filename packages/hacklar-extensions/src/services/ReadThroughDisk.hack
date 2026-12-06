namespace Hacklar;

use namespace HH\Lib\{File, IO, Vec};
enum Promotion: string {
    BEST_EFFORT = 'best-effort';
    REQUIRED = 'required';
    NEVER = 'never';
}
