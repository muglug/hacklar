namespace Lara;

function pdo_execute(\PDO $pdo, WorkerRequest $request): QueryResult {
  $stmt = $pdo->prepare($request['sql']) as \PDOStatement;
  foreach ($request['params'] as $i => $val) {
    $kind = $val is null ? \PDO::PARAM_NULL : ($val is int ? \PDO::PARAM_INT : \PDO::PARAM_STR);
    $stmt->bindValue($i + 1, $val, $kind);
  }
  $stmt->execute();
  $rows = vec[];
  if ($stmt->columnCount() > 0) {
    while (true) {
      $row = $stmt->fetch(\PDO::FETCH_ASSOC);
      if ($row === false) break;
      $rows[] = WorkerFrame::row($row);
    }
  }
  return shape('rows' => $rows, 'affected' => $stmt->rowCount());
}

<<__EntryPoint>>
function sqlite_worker(): void {
  require_once __DIR__.'/../bootstrap.hack';
  load_framework();
  $input = \fopen('php://stdin', 'rb') as resource;
  try {
    $args = \HH\global_get('argv') as vec<_>;
    $pdo = new \PDO('sqlite:'.($args[1] as string));
    $pdo->setAttribute(\PDO::ATTR_ERRMODE, \PDO::ERRMODE_EXCEPTION);
    $pdo->exec('PRAGMA foreign_keys = ON');
    echo WorkerFrame::encode(shape('result' => shape('rows' => vec[], 'affected' => 0)));
    while (true) {
      $line = \fgets($input);
      if (!($line is string)) break;
      try {
        $data = WorkerFrame::decode($line) as dict<_, _>;
        $request = shape(
          'sql' => ($data['sql'] ?? null) as string,
          'params' => ($data['params'] ?? null) as vec<_>,
        );
        echo WorkerFrame::encode(shape('result' => pdo_execute($pdo, $request)));
      } catch (\Throwable $error) {
        echo WorkerFrame::encode(shape('error' => $error->getMessage()));
      }
    }
  } catch (\Throwable $error) {
    echo WorkerFrame::encode(shape('error' => $error->getMessage()));
  }
}
