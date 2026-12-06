namespace Lara;

use namespace HH\Lib\{C, Dict, Regex, SecureRandom};
type SessionValues = dict<string, mixed>;
type SessionState =
  shape('data' => \Lara\SessionValues, 'flash' => \Lara\SessionValues);
