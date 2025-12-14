unit WebApp;

{$H+}
{$codepage utf8}

interface

uses
  Variants,
  SysUtils,
  StrUtils,
  mormot.core.base,
  mormot.core.os,
  mormot.net.http,
  mormot.net.server,
  mormot.net.async,
  mormot.core.mustache,
  mormot.core.json,
  mormot.core.unicode,
  mormot.core.variants;

type
  TWebApp = class
  private
    fHttpServer: THttpAsyncServer;
    function Render(Ctxt: THttpServerRequestAbstract; const aDoc: variant; const aTpl: RawUtf8): cardinal;
  protected
    function ActionIndex(Ctxt: THttpServerRequestAbstract): cardinal;
    function ActionProductsIndex(Ctxt: THttpServerRequestAbstract): cardinal;
    function ActionProductsView(Ctxt: THttpServerRequestAbstract): cardinal;
  public
    constructor Create;
    destructor Destroy; override;
  end;

implementation

const PORT = '8080';

constructor TWebApp.Create;
begin
  inherited Create;
  fHttpServer := THttpAsyncServer.Create(
    '0.0.0.0:' + PORT, nil, nil, '', SystemInfo.dwNumberOfProcessors + 1, 30000, []);

  with fHttpServer do
  begin
    // ルーティング
    Route.Run([urmGet, urmPost], '/', @ActionIndex);
    Route.Get('/products', @ActionProductsIndex);
    Route.Get('/products/view/<id>', @ActionProductsView);

    WaitStarted;
  end;
end;

destructor TWebApp.Destroy;
begin
  fHttpServer.Free;
  inherited Destroy;
end;

// レイアウト
const LAYOUT_TPL: RawUtf8 =
  '<!DOCTYPE>' + #10 +
  '<html lang="ja" data-bs-theme="dark">' + #10 +
    '<head>' + #10 +
      '<meta charset="UTF-8">' + #10 +
      '<meta name="viewport" content="width=device-width, initial-scale=1">' + #10 +
      '<title>Web Application Sample</title>' + #10 +
      // Bootstrap 5 CSS
      '<link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">' + #10 +
    '</head>' + #10 +
    '<body>' + #10 +
      '<div class="container py-4">' + #10 +
        '<h1 class="mb-3">Free Pascal + mORMot2</h1>' + #10 +
        '<p class="text-muted">Simple Web Application by mORMot2</p>' + #10 +

        // Bootstrapナビゲーション
        '<nav class="mb-4">' + #10 +
          '<a class="btn btn-primary me-2" href="/">トップページ</a>' + #10 +
          '<a class="btn btn-secondary" href="/products">商品一覧</a>' + #10 +
        '</nav>' + #10 +
        // メインコンテンツ部
        '<div id="main-content" class="mt-3">' + #10 +
          '{{>main_content}}' + #10 +
        '</div>' + #10 +
      '</div>' + #10 +
      // Bootstrap JS
      '<script src="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/js/bootstrap.bundle.min.js"></script>' + #10 +
      // HTMX
      '<script src="https://unpkg.com/htmx.org/dist/htmx.min.js"></script>' + #10 +
    '</body>' + #10 +
  '</html>';

//
//  レンダリング
//
function TWebApp.Render(Ctxt: THttpServerRequestAbstract;
  const aDoc: variant; const aTpl: RawUtf8): cardinal;
var
  HeaderValue: RawUtf8;
  Must: TSynMustache;
  partials: TSynMustachePartials;
begin
  Result := 200;
  Ctxt.OutContenttype := 'text/html; charset=utf-8';

  FindNameValue(Ctxt.InHeaders, 'HX-REQUEST:', HeaderValue);

  // HTMXから
  if HeaderValue <> '' then
  begin
    Must := TSynMustache.Parse(aTpl);
    Ctxt.OutContent := Must.Render(aDoc);
  end
  // 全ページ
  else
  begin
    partials := TSynMustachePartials.Create();
    try
      partials.Add('main_content', aTpl);
      Must := TSynMustache.Parse(LAYOUT_TPL);
      Ctxt.OutContent := Must.Render(aDoc, partials);
    finally
      partials.Free;
    end;
  end;

end;

//
// ルーティング ----------------------------------------
//

// ----------------------------------------
// トップページ('/')
// ----------------------------------------
const INPUT_FORM_TPL: RawUtf8 =
    '<h2>トップページ(POSTサンプル)</h2>' + #10 +
    '<form hx-post="/" hx-target="#main-content">' + #10 +
      '<label for="your-name">あなたの名前：</label>' + #10 +
      '<input type="text" name="your-name" id="your-name" value="{{ your_name }}">' + #10 +
      '<button>送信</button>' + #10 +
    '</form>' + #10 +
    '{{#your_name}}' + #10 +
      '<h3>こんにちは。{{ your_name }}さん</h3>' + #10 +
    '{{/your_name}}';

function TWebApp.ActionIndex(Ctxt: THttpServerRequestAbstract): cardinal;
var
  Doc: variant;
  fYourName : RawUtf8;
begin
  Result := 200;

  Doc := _ObjFast([]);

  if IsPost(Ctxt.Method) then
  begin
    // 2.3.stableでは、UrlDecodeParamは先頭に'?'がある文字列の入力を
    // 前提としている。(Issueで連絡済み)
    // Masterは既に対応済みとなっているが、2.3.stable以前であれば先頭に
    // '?'を付けること。
    UrlDecodeParam(PUtf8Char(Ctxt.InContent), 'YOUR-NAME=', fYourName);

    // 入力がある場合のみ値をセット
    if fYourName <> '' then
      Doc.Add('your_name', fYourName);
  end;

  // レンダリング
  Result := Render(Ctxt, Doc, INPUT_FORM_TPL);

end;

// ----------------------------------------
// 製品一覧ページ('/products')
// ----------------------------------------
const PRODUCTS_INDEX_TPL: RawUtf8 =
  '<h2>製品一覧(Query Parameterサンプル)</h2>' + #10 +
  '<table class="table table-striped table-bordered">' + #10 +
    '<thead><tr>' + #10 +
      '<th>ID</th><th>製品名</th><th>種別</th>' + #10 +
      '<th><a href="#" hx-get="/products?sortdir={{sort_dir}}" hx-target="#main-content" hx-swap="innerHTML" hx-push-url="true">' +
        '単価</a></th>' + #10 +
      '<th>在庫</th>' + #10 + 
    '</tr></thead>' + #10 +
    '<tbody>' + #10 +
    '{{#products}}' + #10 +
      '<tr>' + #10 +
        '<td>{{id}}</td>' + #10 +
        '<td><a href="products/view/{{id}}">{{name}}</a></td>' + #10 +
        '<td>{{category}}</td>' + #10 +
        '<td class="text-end">{{price}}</td>' + #10 +
        '<td class="text-end">{{stock}}</td>' + #10 +
      '</tr>' + #10 +
    '{{/products}}' + #10 +
    '</tbody>' + #10 +
  '</table>';

// サンプルデータ
const PRODUCTS_SAMPLEDATA: RawUtf8 = 
'[' +
  '{ "id": 1, "name": "ワイヤレスマウス", "category": "PC周辺機器", "price": 1980, "stock": 25 },' +
  '{ "id": 2, "name": "USB-C ケーブル 1m", "category": "アクセサリ", "price": 580, "stock": 120 },' +
  '{ "id": 3, "name": "32GB メモリカード", "category": "ストレージ", "price": 1480, "stock": 40 },' +
  '{ "id": 4, "name": "Bluetooth スピーカー", "category": "オーディオ", "price": 2980, "stock": 15 },' +
  '{ "id": 5, "name": "ゲーミングキーボード", "category": "PC周辺機器", "price": 4980, "stock": 8 },' +
  '{ "id": 6, "name": "HDMIケーブル 2m", "category": "アクセサリ", "price": 780, "stock": 62 },' +
  '{ "id": 7, "name": "LED デスクライト", "category": "照明", "price": 2580, "stock": 33 },' +
  '{ "id": 8, "name": "ノートPCスタンド", "category": "PC周辺機器", "price": 1680, "stock": 19 },' +
  '{ "id": 9, "name": "Type-C ハブ（4ポート）", "category": "アクセサリ", "price": 2280, "stock": 12 },' +
  '{ "id": 10, "name": "ポータブルSSD 500GB", "category": "ストレージ", "price": 7980, "stock": 5 }' +
']';

// ソート用比較関数
function FuncComparePrice(const V1, V2: variant): PtrInt;
begin
  if V1.price < V2.price then
    Result := -1
  else if V1.price > V2.price then
    Result := 1
  else
    Result := 0;
end;

function TWebApp.ActionProductsIndex(Ctxt: THttpServerRequestAbstract): cardinal;
var
  Doc, Products: variant;
  i: integer;
  fSortDir, HeaderValue: RawUtf8;
begin
  Result := 200;

  Doc := _ObjFast([]);

  // クエリパラメータから値の取得
  // 取得したい値のnameは大文字で'='を付ける
  Ctxt.UrlParam('SORTDIR=', fSortDir);
  Doc.Add('sort_dir', IfThen(fSortDir = 'desc', 'asc', 'desc'));

  // 架空の商品データをセット
  // 通常はDB等から取得するはず
  _Json(PRODUCTS_SAMPLEDATA, Products);
  TDocVariantData(Products).SortByValue(@FuncComparePrice, fSortDir = 'desc');

  for i := 0 to Products._count-1 do
  begin
    Products.Value[i].price := formatfloat('#,##0', Products.Value[i].price);
    Products.Value[i].stock := formatfloat('#,##0', Products.Value[i].stock);
  end;
  Doc.Add('products', Products);

  // レンダリング
  Result := Render(Ctxt, Doc, PRODUCTS_INDEX_TPL);
end;

// ----------------------------------------
// 製品詳細ページ('/products')
// ----------------------------------------
const PRODUCT_DETAIL_TPL: RawUtf8 =
  '<h2 class="mb-4">製品詳細(Path Parameterサンプル)</h2>' + #10 +
  '<div style="font-size:1.2em; max-width:1200px;">' + #10 +
    '<div class="row py-2 border-bottom">' + #10 +
      '<div class="col-2 fw-bold">ID</div><div class="col-10">{{id}}</div>' + #10 +
    '</div>' + #10 +
    '<div class="row py-2 border-bottom">' + #10 +
      '<div class="col-2 fw-bold">製品名</div><div class="col-10">{{name}}</div>' + #10 +
    '</div>' + #10 +
    '<div class="row py-2 border-bottom">' + #10 +
      '<div class="col-2 fw-bold">種別</div><div class="col-10">{{category}}</div>' + #10 +
    '</div>' + #10 +
    '<div class="row py-2 border-bottom">' + #10 +
      '<div class="col-2 fw-bold">単価</div>' + #10 +
        '<div class="col-10"><div class="row">' + #10 +
            '<div class="col-1 text-end">{{price}}</div>' + #10 + 
        '</div></div>' + #10 +
    '</div>' + #10 +
    '<div class="row py-2 border-bottom">' + #10 +
      '<div class="col-2 fw-bold">在庫</div>' + #10 +
      '<div class="col-10"><div class="row">' + #10 +
        '<div class="col-1 text-end">{{stock}}</div>' + #10 +
      '</div></div>' + #10 +
    '</div>' + #10 +
  '</div>';

function TWebApp.ActionProductsView(Ctxt: THttpServerRequestAbstract): cardinal;
var
  Doc, Products: variant;
  aId: Int64;
  i: integer;
begin
  Result := 200;

  Ctxt.RouteInt64('id', aId);

  Doc := unassigned;

  // 架空の商品データを用意
  // (通常はDB等から取得するはず)
  _Json(PRODUCTS_SAMPLEDATA, Products);
  // 指定のIDに該当するレコードを取得
  for i := 0 to Products._count-1 do
  begin
    if Products.Value[i].id = aId then
    begin
      Doc := _Copy(Products.Value[i]);
      break;
    end;
  end;

  // 対象のレコードが見つからなければ404
  if VarIsEmpty(Doc) then
  begin
    Result := 404;
    Exit;
  end;

  // 表示の書式を整える
  Doc.price := formatfloat('#,##0', Doc.price);
  Doc.stock := formatfloat('#,##0', Doc.stock);

  // レンダリング
  Result := Render(Ctxt, Doc, PRODUCT_DETAIL_TPL);
end;

end.