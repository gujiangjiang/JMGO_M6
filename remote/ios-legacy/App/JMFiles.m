#import "JMTools.h"
#import "JMKeychain.h"

static NSString *documents(void) { return [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) objectAtIndex:0]; }
static BOOL leaf(NSString *name) {
    return name.length && ![name isEqual:@"."] && ![name isEqual:@".."] && JMQuote(name) &&
        [name rangeOfString:@"/"].location==NSNotFound && [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=255;
}
@interface JMFiles () <UISearchBarDelegate>
@end
@implementation JMFiles {
    NSArray *_all;
    UISearchBar *_search;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=self.local ? @"本地文件" : @"投影仪文件";
    if (!self.path) self.path=self.local ? documents() : @"/sdcard";
    _search=[[UISearchBar alloc] initWithFrame:CGRectMake(0,0,320,44)]; _search.barStyle=UIBarStyleBlack;
    _search.placeholder=@"筛选文件名"; _search.delegate=self; _table.tableHeaderView=_search;
    [self button:@"刷新" action:@selector(refresh)];
    if (!self.local) [self button:@"新建目录" action:@selector(newFolder)];
    [self button:self.local ? @"投影文件" : @"本地文件" action:@selector(otherFiles)];
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; if (!_busy) [self refresh]; }
- (void)otherFiles {
    if (_busy) return;
    JMFiles *page=[JMFiles new]; page.ip=self.ip; page.local=!self.local;
    page.destination=self.local ? nil : self.path;
    if (self.local) page.path=self.destination ?: @"/sdcard";
    [self.navigationController pushViewController:page animated:YES];
}
- (void)refresh {
    if (_busy) return;
    [_search resignFirstResponder];
    if (self.local) {
        NSMutableArray *rows=[NSMutableArray array]; NSFileManager *fm=[NSFileManager defaultManager];
        NSError *error=nil; NSArray *names=[fm contentsOfDirectoryAtPath:self.path error:&error];
        if (!names) { [self notice:@"无法读取本地目录" text:error.localizedDescription]; return; }
        for (NSString *name in names) {
            NSDictionary *a=[fm attributesOfItemAtPath:[self.path stringByAppendingPathComponent:name] error:NULL];
            if (!leaf(name) || (![a[NSFileType] isEqual:NSFileTypeRegular] && ![a[NSFileType] isEqual:NSFileTypeDirectory])) continue;
            [rows addObject:@{@"name":name,@"dir":@([a[NSFileType] isEqual:NSFileTypeDirectory]),@"size":a[NSFileSize] ?: @0}];
        }
        _all=rows; [self filter]; return;
    }
    NSString *path=self.path; __weak JMFiles *weak=self;
    [self run:^id(JMADB *adb,NSString *ip) { return [adb files:path ip:ip identity:[JMKeychain new]]; }
        done:^(id rows) { JMFiles *page=weak; if (page) { page->_all=rows; [page filter]; } }];
}
- (void)filter {
    NSMutableArray *rows=[NSMutableArray array];
    for (NSDictionary *file in _all) {
        NSString *name=file[@"name"];
        if (_search.text.length && [name rangeOfString:_search.text options:NSCaseInsensitiveSearch].location==NSNotFound) continue;
        NSMutableDictionary *row=[file mutableCopy]; row[@"title"]=name;
        row[@"detail"]=[file[@"dir"] boolValue] ? @"文件夹" : JMBytes([file[@"size"] unsignedLongLongValue]);
        row[@"icon"]=[file[@"dir"] boolValue] ? @3 : @4; row[@"action"]=@YES; [rows addObject:row];
    }
    _items=[rows sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        if ([a[@"dir"] boolValue]!=[b[@"dir"] boolValue]) return [a[@"dir"] boolValue] ? NSOrderedAscending : NSOrderedDescending;
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];
    [_table reloadData];
    NSString *path=self.local ? [@"本地 /" stringByAppendingString:[self.path substringFromIndex:MIN(self.path.length,documents().length)]] : self.path;
    [self message:[NSString stringWithFormat:@"%@ · %lu 项",path,(unsigned long)_items.count]];
}
- (void)searchBar:(UISearchBar *)search textDidChange:(NSString *)text { [self filter]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)search { [search resignFirstResponder]; }
- (void)select:(NSDictionary *)file {
    [_search resignFirstResponder]; NSString *path=[self.path stringByAppendingPathComponent:file[@"name"]];
    if ([file[@"dir"] boolValue]) {
        JMFiles *page=[JMFiles new]; page.ip=self.ip; page.local=self.local; page.path=path; page.destination=self.destination;
        [self.navigationController pushViewController:page animated:YES]; return;
    }
    BOOL apk=[[[path pathExtension] lowercaseString] isEqual:@"apk"];
    NSMutableArray *options=[NSMutableArray arrayWithArray:self.local ? @[@"打开 / 导出",@"上传到投影仪",@"删除本地副本"] : @[@"下载到本机",@"重命名",@"删除文件"]];
    if (apk) [options addObject:@"在投影仪安装 APK"];
    __weak JMFiles *weak=self;
    [self choose:file[@"name"] options:options destructive:2 done:^(NSInteger index) {
        JMFiles *page=weak; if (!page) return;
        if (index==0) { if (page.local) [page share:[NSURL fileURLWithPath:path]]; else [page download:file]; }
        else if (index==1) { if (page.local) [page upload:file install:NO]; else [page rename:file]; }
        else if (index==2) [page confirm:@"永久删除此文件？" text:[NSString stringWithFormat:@"%@\n%@\n此操作无法撤销。",page.local ? @"本机副本" : page.ip,file[@"name"]] action:^{ [weak removeFile:file]; }];
        else [page confirm:@"安装 APK？" text:[NSString stringWithFormat:@"%@\n%@\n请确认来源可信；可能替换现有应用。",page.ip,file[@"name"]] action:^{
            JMFiles *p=weak; if (p.local) [p upload:file install:YES]; else [p installPath:path cleanup:NO];
        }];
    }];
}
- (void)command:(NSString *)command done:(void (^)(NSString *text))done {
    [self run:^id(JMADB *adb,NSString *ip) { return [adb execute:command ip:ip identity:[JMKeychain new]]; } done:done];
}
- (void)download:(NSDictionary *)file {
    if ([file[@"size"] unsignedLongLongValue]>JMTransferLimit) { [self notice:@"文件过大" text:@"Classic 单文件传输上限 32 MiB。请使用电脑传输更大的文件。"]; return; }
    NSString *remote=[self.path stringByAppendingPathComponent:file[@"name"]];
    NSString *name=[NSString stringWithFormat:@"%@-%@.%@",[file[@"name"] stringByDeletingPathExtension],[[[NSProcessInfo processInfo] globallyUniqueString] substringToIndex:8],[file[@"name"] pathExtension]];
    NSString *target=[documents() stringByAppendingPathComponent:name],*part=[target stringByAppendingString:@".part"];
    __weak JMFiles *weak=self;
    [self run:^id(JMADB *adb,NSString *ip) {
        if (![adb download:remote to:part ip:ip identity:[JMKeychain new]]) return nil;
        return [[NSFileManager defaultManager] moveItemAtPath:part toPath:target error:NULL] ? target : nil;
    } done:^(id result) {
        JMFiles *page=weak; if (!page) return;
        [page message:@"下载完成 · 已保存到本地文件"];
        [page choose:@"下载完成" options:@[@"打开 / 导出"] destructive:-1 done:^(NSInteger index) { (void)index; [weak share:[NSURL fileURLWithPath:result]]; }];
    }];
}
- (void)upload:(NSDictionary *)file install:(BOOL)install {
    if ([file[@"size"] unsignedLongLongValue]>JMTransferLimit) { [self notice:@"文件过大" text:@"单文件上限 32 MiB，不会开始传输。"]; return; }
    NSString *dir=self.destination ?: @"/sdcard",*local=[self.path stringByAppendingPathComponent:file[@"name"]];
    __weak JMFiles *weak=self;
    void (^begin)(NSString *)=^(NSString *name) {
        JMFiles *page=weak; if (!page) return;
        if (!leaf(name) || !JMStoragePath(dir,YES)) { [page notice:@"名称无效" text:@"只输入一个文件名，不能包含 /、空字符或 ..。"]; return; }
        NSString *uuid=[[NSProcessInfo processInfo] globallyUniqueString];
        NSString *temp=[dir stringByAppendingPathComponent:[NSString stringWithFormat:@".jmgo-%@.%@",uuid,install ? @"apk" : @"part"]];
        NSString *target=[dir stringByAppendingPathComponent:name];
        [page run:^id(JMADB *adb,NSString *ip) { return [adb upload:local to:temp ip:ip identity:[JMKeychain new]] ? temp : nil; }
            done:^(id staged) {
                JMFiles *p=weak; if (!p) return;
                if (install) { [p installPath:staged cleanup:YES]; return; }
                NSString *q=JMQuote(target),*t=JMQuote(staged);
                NSString *cmd=[NSString stringWithFormat:@"[ ! -e %@ ] && [ ! -L %@ ] && mv -n %@ %@ && [ ! -e %@ ]",q,q,t,q,t];
                [p command:cmd done:^(NSString *text) { (void)text; [weak message:@"上传完成 · 未覆盖已有文件"]; }];
            }];
    };
    if (install) begin(file[@"name"]);
    else [self prompt:@"上传文件 · 不覆盖" text:[NSString stringWithFormat:@"目标 %@ · %@\n输入文件名。中断时可能留下 .jmgo-*.part，可在投影文件中删除。",self.ip,dir] initial:file[@"name"] done:begin];
}
- (void)installPath:(NSString *)path cleanup:(BOOL)cleanup {
    if (!JMStoragePath(path,NO)) return;
    NSString *q=JMQuote(path);
    NSString *command=cleanup ? [NSString stringWithFormat:@"pm install -r %@; result=$?; rm -f %@; [ \"$result\" = 0 ]",q,q] : [NSString stringWithFormat:@"pm install -r %@",q];
    __weak JMFiles *weak=self;
    [self run:^id(JMADB *adb,NSString *ip) {
        NSString *text=[adb execute:command ip:ip identity:[JMKeychain new]];
        if (![[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] hasSuffix:@"Success"]) { if (text.length) adb.problem=text; return nil; }
        return text;
    } done:^(id result) { (void)result; [weak notice:@"安装完成" text:@"投影仪已返回 Success。请到应用管理刷新查看。"]; }];
}
- (void)removeFile:(NSDictionary *)file {
    NSString *path=[self.path stringByAppendingPathComponent:file[@"name"]];
    if (self.local) {
        NSError *error=nil;
        if (![[NSFileManager defaultManager] removeItemAtPath:path error:&error]) [self notice:@"删除失败" text:error.localizedDescription];
        [self refresh]; return;
    }
    if (!JMStoragePath(path,NO)) return;
    NSString *q=JMQuote(path); __weak JMFiles *weak=self;
    [self command:[NSString stringWithFormat:@"[ -f %@ ] && [ ! -L %@ ] && rm %@",q,q,q] done:^(NSString *text) { (void)text; [weak refresh]; }];
}
- (void)rename:(NSDictionary *)file {
    __weak JMFiles *weak=self; NSString *source=[self.path stringByAppendingPathComponent:file[@"name"]],*dir=self.path;
    [self prompt:@"重命名 · 不覆盖" text:file[@"name"] initial:file[@"name"] done:^(NSString *name) {
        JMFiles *page=weak; if (!page) return;
        if (!leaf(name) || [name isEqual:file[@"name"]]) { [page notice:@"名称无效" text:@"请填写一个不同的文件名，不含 / 或 ..。"]; return; }
        NSString *dest=[dir stringByAppendingPathComponent:name]; if (!JMStoragePath(dest,NO)) return;
        NSString *s=JMQuote(source),*d=JMQuote(dest);
        [page command:[NSString stringWithFormat:@"[ ! -L %@ ] && [ ! -e %@ ] && [ ! -L %@ ] && mv -n %@ %@ && [ ! -e %@ ]",s,d,d,s,d,s]
            done:^(NSString *text) { (void)text; [weak refresh]; }];
    }];
}
- (void)newFolder {
    __weak JMFiles *weak=self; NSString *dir=self.path;
    [self prompt:@"新建目录" text:dir initial:@"新建文件夹" done:^(NSString *name) {
        JMFiles *page=weak; if (!page) return;
        NSString *path=[dir stringByAppendingPathComponent:name];
        if (!leaf(name) || !JMStoragePath(path,NO)) { [page notice:@"名称无效" text:@"请只输入一个文件夹名。"]; return; }
        NSString *q=JMQuote(path);
        [page command:[NSString stringWithFormat:@"[ ! -e %@ ] && [ ! -L %@ ] && mkdir %@",q,q,q] done:^(NSString *text) { (void)text; [weak refresh]; }];
    }];
}
@end
