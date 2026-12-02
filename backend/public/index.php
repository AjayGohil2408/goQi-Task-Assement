<?php
declare(strict_types=1);

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');

function envv(string $key, string $default = ''): string { return (string)(getenv($key) ?: $default); }
function respond(int $code, mixed $data): never { http_response_code($code); if ($code !== 204) echo json_encode($data, JSON_UNESCAPED_SLASHES); exit; }
function body(): array { $v=json_decode(file_get_contents('php://input'),true); if (!is_array($v)) respond(400,['error'=>'Request body must be valid JSON']); return $v; }
function db(): PDO { static $pdo=null; if (!$pdo) { $pdo=new PDO('mysql:host='.envv('DB_HOST','db').';port='.envv('DB_PORT','3306').';dbname='.envv('DB_NAME','task_manager').';charset=utf8mb4',envv('DB_USER','task_app'),envv('DB_PASSWORD'),[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC]); } return $pdo; }
function cleanTask(array $v): array {
  $rawTitle=$v['title']??''; $rawDescription=$v['description']??'';
  $status=$v['status']??'todo'; $priority=$v['priority']??'medium'; $due=$v['due_date']??null;
  if (!is_string($rawTitle)||!is_string($rawDescription)||!is_string($status)||!is_string($priority)) respond(422,['error'=>'Title, description, status, and priority must be strings']);
  $title=trim($rawTitle); $description=trim($rawDescription);
  if ($title==='' || mb_strlen($title)>160) respond(422,['error'=>'Title is required and must be at most 160 characters']);
  if (mb_strlen($description)>10000) respond(422,['error'=>'Description must be at most 10000 characters']);
  if (!in_array($status,['todo','in-progress','done'],true)) respond(422,['error'=>'Invalid status']);
  if (!in_array($priority,['low','medium','high'],true)) respond(422,['error'=>'Invalid priority']);
  if ($due!==null && (!is_string($due) || !preg_match('/^\d{4}-\d{2}-\d{2}$/',$due) || !checkdate((int)substr($due,5,2),(int)substr($due,8,2),(int)substr($due,0,4)))) respond(422,['error'=>'Due date must be a valid YYYY-MM-DD date']);
  return [$title,$description,$status,$priority,$due];
}
function taskOwner(array $input,array $user,?array $existing=null): int {
  $default=(int)($existing['user_id']??$user['id']);
  if (array_key_exists('user_id',$input)) {
    $raw=$input['user_id'];
    if (!(is_int($raw)||(is_string($raw)&&ctype_digit($raw))) || (int)$raw<1) respond(422,['error'=>'Owner user_id must be a positive integer']);
    $requested=(int)$raw;
    if ($user['role']!=='admin'&&$requested!==(int)$user['id']) respond(403,['error'=>'You cannot assign a task to another user']);
    if ($user['role']==='admin') {
      $check=db()->prepare('SELECT 1 FROM users WHERE id=?'); $check->execute([$requested]);
      if (!$check->fetchColumn()) respond(422,['error'=>'Owner user was not found']);
    }
    return $requested;
  }
  return $user['role']==='admin'?$default:(int)$user['id'];
}
function b64url(string $value): string { return rtrim(strtr(base64_encode($value), '+/', '-_'), '='); }
function variantToken(array $user): ?string {
  $secret=envv('VARIANT_JWT_SECRET'); if ($secret==='') return null;
  $now=time(); $header=b64url((string)json_encode(['alg'=>'HS256','typ'=>'JWT']));
  $payload=b64url((string)json_encode(['sub'=>(int)$user['id'],'role'=>$user['role'],'iat'=>$now,'exp'=>$now+1800]));
  return $header.'.'.$payload.'.'.b64url(hash_hmac('sha256',$header.'.'.$payload,$secret,true));
}

session_name('goqi_session');
session_set_cookie_params(['httponly'=>true,'secure'=>(!empty($_SERVER['HTTPS'])&&$_SERVER['HTTPS']!=='off'),'samesite'=>'Lax','path'=>'/','lifetime'=>0]);
ini_set('session.gc_maxlifetime','1800'); session_start();
if (!empty($_SESSION['last_seen']) && time()-(int)$_SESSION['last_seen']>1800) { $_SESSION=[]; session_destroy(); session_start(); }
// Refresh account data on each request so changed roles and deleted accounts
// take effect without waiting for the session idle timeout.
if (!empty($_SESSION['user']['id'])) {
  $currentUser=db()->prepare('SELECT u.id,u.name,u.email,r.name role FROM users u JOIN roles r ON r.id=u.role_id WHERE u.id=?');
  $currentUser->execute([(int)$_SESSION['user']['id']]);
  $currentUser=$currentUser->fetch();
  if (!$currentUser) { $_SESSION=[]; session_destroy(); session_start(); }
  else { $currentUser['id']=(int)$currentUser['id']; $_SESSION['user']=$currentUser; }
}
$_SESSION['last_seen']=time();
$method=$_SERVER['REQUEST_METHOD']; $path=parse_url($_SERVER['REQUEST_URI'],PHP_URL_PATH); $path=preg_replace('#^/api#','',$path) ?: '/';
$route=explode('/',trim($path,'/')); $route=array_values(array_filter($route,'strlen'));
$bodylessLogout=$method==='POST'&&($route[0]??'')==='auth'&&($route[1]??'')==='logout';
$input=in_array($method,['POST','PUT','PATCH'],true)&&!$bodylessLogout?body():[];
if (isset($route[0]) && $route[0]==='auth') {
  if (($route[1]??'')==='register' && $method==='POST') {
    if (!is_string($input['name']??null)||!is_string($input['email']??null)||!is_string($input['password']??null)) respond(422,['error'=>'Name, email, and password must be strings']);
    $name=trim($input['name']); $email=strtolower(trim($input['email'])); $pw=$input['password'];
    if ($name===''||mb_strlen($name)>100||strlen($email)>254||!filter_var($email,FILTER_VALIDATE_EMAIL)||strlen($pw)<10||strlen($pw)>200) respond(422,['error'=>'Enter a name, valid email, and password of 10–200 characters']);
    try { $s=db()->prepare('INSERT INTO users(name,email,password_hash) VALUES(?,?,?)'); $s->execute([$name,$email,password_hash($pw,PASSWORD_DEFAULT)]); }
    catch (PDOException $e) { if ($e->getCode()==='23000') respond(409,['error'=>'An account with that email already exists']); throw $e; }
    session_regenerate_id(true); $_SESSION['user']=['id'=>(int)db()->lastInsertId(),'name'=>$name,'email'=>$email,'role'=>'user']; $_SESSION['csrf']=bin2hex(random_bytes(32)); respond(201,['user'=>$_SESSION['user'],'csrf'=>$_SESSION['csrf'],'variant_token'=>variantToken($_SESSION['user'])]);
  }
  if (($route[1]??'')==='login' && $method==='POST') {
    if (!is_string($input['email']??null)||!is_string($input['password']??null)) respond(422,['error'=>'Email and password must be strings']);
    $s=db()->prepare('SELECT u.id,u.name,u.email,u.password_hash,r.name role FROM users u JOIN roles r ON r.id=u.role_id WHERE u.email=?'); $s->execute([strtolower(trim($input['email']))]); $u=$s->fetch();
    if (!$u||!password_verify($input['password'],$u['password_hash'])) respond(401,['error'=>'Email or password is incorrect']);
    session_regenerate_id(true); unset($u['password_hash']); $u['id']=(int)$u['id']; $_SESSION['user']=$u; $_SESSION['csrf']=bin2hex(random_bytes(32)); respond(200,['user'=>$u,'csrf'=>$_SESSION['csrf'],'variant_token'=>variantToken($u)]);
  }
  if (($route[1]??'')==='me' && $method==='GET') { if (empty($_SESSION['user'])) respond(200,['user'=>null]); respond(200,['user'=>$_SESSION['user'],'csrf'=>$_SESSION['csrf']??'','variant_token'=>variantToken($_SESSION['user'])]); }
  if (($route[1]??'')==='logout' && $method==='POST') { if (!empty($_SESSION['user']) && !hash_equals((string)($_SESSION['csrf']??''),(string)($_SERVER['HTTP_X_CSRF_TOKEN']??''))) respond(403,['error'=>'Invalid CSRF token']); $_SESSION=[]; session_destroy(); respond(200,['ok'=>true]); }
  respond(404,['error'=>'Route not found']);
}
if (empty($_SESSION['user'])) respond(401,['error'=>'Authentication required']);
$user=$_SESSION['user'];
if (in_array($method,['POST','PUT','PATCH','DELETE'],true) && !hash_equals((string)($_SESSION['csrf']??''),(string)($_SERVER['HTTP_X_CSRF_TOKEN']??''))) respond(403,['error'=>'Invalid CSRF token']);
if (($route[0]??'')==='users' && $method==='GET') { if ($user['role']!=='admin') respond(403,['error'=>'Admin role required']); respond(200,['users'=>db()->query('SELECT u.id,u.name,u.email,r.name role FROM users u JOIN roles r ON r.id=u.role_id ORDER BY u.name')->fetchAll()]); }
if (($route[0]??'')!=='tasks') respond(404,['error'=>'Route not found']);
if (($route[0]??'')==='tasks' && (count($route)>2 || (isset($route[1])&&(!ctype_digit($route[1])||(int)$route[1]<1)))) respond(404,['error'=>'Route not found']);
$id=isset($route[1])?(int)$route[1]:null; $admin=$user['role']==='admin';
if ($method==='GET' && !$id) {
  $status=$_GET['status']??null; if ($status!==null&&!in_array($status,['todo','in-progress','done'],true)) respond(422,['error'=>'Invalid status filter']);
  $page=max(1,(int)($_GET['page']??1)); $limit=min(50,max(1,(int)($_GET['limit']??10))); $offset=($page-1)*$limit;
  $where=[];$params=[]; if (!$admin) {$where[]='t.user_id=?';$params[]=$user['id'];} if($status){$where[]='t.status=?';$params[]=$status;}
  $sql='SELECT t.id,t.title,t.description,t.status,t.priority,t.due_date,t.user_id,t.created_at,t.updated_at,u.name owner_name FROM tasks t JOIN users u ON u.id=t.user_id'.($where?' WHERE '.implode(' AND ',$where):'').' ORDER BY t.due_date IS NULL,t.due_date,t.id LIMIT '.(int)$limit.' OFFSET '.(int)$offset;
  $s=db()->prepare($sql);$s->execute($params);$tasks=$s->fetchAll();$countSql='SELECT COUNT(*) FROM tasks t'.($where?' WHERE '.implode(' AND ',$where):'');$c=db()->prepare($countSql);$c->execute($params);respond(200,['tasks'=>$tasks,'page'=>$page,'limit'=>$limit,'total'=>(int)$c->fetchColumn()]);
}
if ($method==='POST'&&!$id) { [$title,$description,$status,$priority,$due]=cleanTask($input);$owner=taskOwner($input,$user);$s=db()->prepare('INSERT INTO tasks(user_id,title,description,status,priority,due_date) VALUES(?,?,?,?,?,?)');$s->execute([$owner,$title,$description,$status,$priority,$due]);respond(201,['task'=>['id'=>(int)db()->lastInsertId()]]); }
if (!$id) respond(404,['error'=>'Route not found']);
$s=db()->prepare('SELECT id,user_id FROM tasks WHERE id=?');$s->execute([$id]);$existing=$s->fetch();if(!$existing)respond(404,['error'=>'Task not found']);if(!$admin&&(int)$existing['user_id']!==(int)$user['id'])respond(403,['error'=>'You cannot access this task']);
if ($method==='GET') { $s=db()->prepare('SELECT t.id,t.title,t.description,t.status,t.priority,t.due_date,t.user_id,t.created_at,t.updated_at,u.name owner_name FROM tasks t JOIN users u ON u.id=t.user_id WHERE t.id=?');$s->execute([$id]);respond(200,['task'=>$s->fetch()]); }
if ($method==='PUT') { [$title,$description,$status,$priority,$due]=cleanTask($input);$owner=taskOwner($input,$user,$existing);$s=db()->prepare('UPDATE tasks SET user_id=?,title=?,description=?,status=?,priority=?,due_date=? WHERE id=?');$s->execute([$owner,$title,$description,$status,$priority,$due,$id]);respond(200,['ok'=>true]); }
if ($method==='DELETE') { $s=db()->prepare('DELETE FROM tasks WHERE id=?');$s->execute([$id]);respond(204,null); }
respond(405,['error'=>'Method not allowed']);
