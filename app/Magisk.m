#import <UIKit/UIKit.h>
#import "Store.h"

typedef NS_ENUM(NSInteger, WGPage){WGHome, WGPackages, WGSources, WGInstalled};
static UIColor *teal(void){return [UIColor colorWithRed:0.03 green:0.63 blue:0.56 alpha:1];}
static NSArray *resource(NSString *name){
    NSURL *url=[NSBundle.mainBundle URLForResource:name withExtension:@"json"];
    NSData *data=url?[NSData dataWithContentsOfURL:url]:nil;
    id result=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
    return [result isKindOfClass:NSArray.class]?result:@[];
}
static void message(UIViewController *from,NSString *title,NSString *body){
    UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:body preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Закрыть" style:UIAlertActionStyleCancel handler:nil]];
    [from presentViewController:a animated:YES completion:nil];
}
static void handoff(UIViewController *from,NSString *kind,NSString *value){
    NSURL *url=[NSURL URLWithString:[NSString stringWithFormat:@"sileo://%@/%@",kind,value]];
    if(!url) return;
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL ok){
        if(!ok) message(from,@"Не удалось открыть Sileo",[NSString stringWithFormat:@"Проверь, установлен ли Sileo. Искомое значение\n%@",value]);
    }];
}
static BOOL validSource(NSString *text){
    NSURLComponents *url=[NSURLComponents componentsWithString:text];
    return [url.scheme.lowercaseString isEqual:@"https"] && url.host.length && !url.user && !url.password && !url.fragment && !url.query;
}

@interface WGPlan : UIViewController
@property(nonatomic,copy) NSString *log,*action,*identifier;
@property(nonatomic) BOOL allowed;
@end
@implementation WGPlan
- (void)viewDidLoad{
    [super viewDidLoad];self.title=@"План APT";
    UITextView *view=[UITextView new];view.editable=NO;view.text=self.log;
    view.font=[UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    view.textContainerInset=UIEdgeInsetsMake(16,12,16,12);self.view=view;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:(self.allowed?@"Применить":@"Sileo") style:UIBarButtonItemStyleDone target:self action:@selector(confirm)];
}
- (void)confirm{
    if(!self.allowed){handoff(self,@"package",self.identifier);return;}
    BOOL removal=[self.action isEqual:@"remove"];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:removal?@"Удалить пакет?":@"Применить план APT?" message:self.identifier preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:removal?@"Удалить":@"Установить" style:removal?UIAlertActionStyleDestructive:UIAlertActionStyleDefault handler:^(id item){
        self.navigationItem.rightBarButtonItem.enabled=NO;
        self.title=@"APT работает…";
        UIBackgroundTaskIdentifier task=[UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:nil];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            BOOL success=NO;NSString *result=WGApply(self.action,self.identifier,&success);
            dispatch_async(dispatch_get_main_queue(),^{
                self.title=success?@"Готово":@"Ошибка APT";
                ((UITextView *)self.view).text=result;
                self.allowed=NO;self.navigationItem.rightBarButtonItem.title=@"Sileo";self.navigationItem.rightBarButtonItem.enabled=YES;
                [NSNotificationCenter.defaultCenter postNotificationName:@"WGTransactionFinished" object:nil];
                if(task!=UIBackgroundTaskInvalid)[UIApplication.sharedApplication endBackgroundTask:task];
            });
        });
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

@interface WGDetails : UITableViewController
@property(nonatomic,copy) NSDictionary *package;
@property(nonatomic,copy) NSString *installedVersion;
@end
@implementation WGDetails
- (void)viewDidLoad{[super viewDidLoad]; self.title=self.package[@"name"];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return 2;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section{return section==0?6:(self.package[@"source"]?3:2);}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return s==0?@"Сведения":@"Управление";}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.detailTextLabel.numberOfLines=0; cell.textLabel.numberOfLines=0;
    if(p.section==0){
        NSArray *labels=@[@"Описание",@"Идентификатор",@"Версия пакета",@"Установлено",@"Архитектура",@"Зависимости"];
        NSArray *values=@[self.package[@"description"]?:@"—",self.package[@"package"],self.package[@"version"]?:@"—",self.installedVersion?:@"Нет",self.package[@"architecture"]?:@"—",self.package[@"depends"]?:@"—"];
        cell.textLabel.text=labels[p.row]; cell.detailTextLabel.text=values[p.row];cell.selectionStyle=UITableViewCellSelectionStyleNone;
    }else{
        cell.textLabel.text=@[@"Открыть пакет в Sileo",@"Посмотреть план APT",@"Добавить источник в Sileo"][p.row];
        if(p.row==0)cell.detailTextLabel.text=@"Установка, обновление и удаление";
        if(p.row==2)cell.detailTextLabel.text=self.package[@"source"];
        cell.imageView.image=[UIImage systemImageNamed:@[@"shippingbox",@"list.bullet.rectangle",@"plus.circle"][p.row]];
        cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}
- (void)showPlan:(NSString *)action{
    NSString *identifier=self.package[@"package"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSString *log=WGSimulate(action,identifier);
        BOOL allowed=[log hasPrefix:@"План APT\n"] && WGCanApply(action,identifier);
        dispatch_async(dispatch_get_main_queue(),^{
            if(!self.view.window)return;
            WGPlan *vc=[WGPlan new];vc.action=action;vc.identifier=identifier;vc.log=log;vc.allowed=allowed;
            [self.navigationController pushViewController:vc animated:YES];
        });
    });
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
    [t deselectRowAtIndexPath:p animated:YES];if(p.section!=1)return;
    if(p.row==0){handoff(self,@"package",self.package[@"package"]);return;}
    if(p.row==2){handoff(self,@"source",self.package[@"source"]);return;}
    if(!self.installedVersion){[self showPlan:@"install"];return;}
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"План APT" message:@"Выбери действие для предварительного просмотра." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Установка или обновление" style:UIAlertActionStyleDefault handler:^(id item){[self showPlan:@"install"];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Удаление" style:UIAlertActionStyleDefault handler:^(id item){[self showPlan:@"remove"];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

@interface WGModel : NSObject
@property(nonatomic,copy) NSArray *available,*installed,*sources,*configured;
@property(nonatomic,copy) NSArray<NSString *> *rootlessSources;
@property(nonatomic,copy) NSDictionary *versions;
@property(nonatomic,copy) NSString *status;
@property(nonatomic) BOOL busy;
- (void)refresh;
@end
@implementation WGModel
- (instancetype)init{
    if((self=[super init])){
        _available=resource(@"Catalog");_installed=@[];_versions=@{};_configured=@[];
        _rootlessSources=resource(@"RootlessSources");_sources=resource(@"Sources");_status=@"Чтение базы APT…";
    }
    return self;
}
- (void)refresh{
    if(self.busy)return;self.busy=YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSError *err=nil;NSArray *installed=WGReadInstalled(&err),*local=WGReadAvailable(),*sources=WGConfiguredSources();
        NSMutableDictionary *versions=[NSMutableDictionary dictionary],*available=[NSMutableDictionary dictionary];
        for(NSDictionary *d in installed)versions[d[@"package"]]=d[@"version"]?:@"—";
        for(NSDictionary *d in resource(@"Catalog"))available[d[@"package"]]=d;
        for(NSDictionary *d in local){
            if(![@[@"iphoneos-arm64",@"all"] containsObject:d[@"architecture"]?:@""])continue;
            NSString *key=d[@"package"]; NSMutableDictionary *merged=[NSMutableDictionary dictionaryWithDictionary:d];
            NSDictionary *snapshot=available[key];
            if([snapshot[@"version"] isEqual:d[@"version"]] && snapshot[@"source"])merged[@"source"]=snapshot[@"source"];
            available[key]=merged;
        }
        NSSortDescriptor *byName=[NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(localizedCaseInsensitiveCompare:)];
        NSArray *catalog=[available.allValues sortedArrayUsingDescriptors:@[byName]],*sorted=[installed sortedArrayUsingDescriptors:@[byName]];
        NSString *status=err.localizedDescription?:[NSString stringWithFormat:@"Установлено %lu · В каталоге %lu",(unsigned long)sorted.count,(unsigned long)catalog.count];
        dispatch_async(dispatch_get_main_queue(),^{
            self.available=catalog;self.installed=sorted;self.versions=versions;self.configured=sources;
            self.status=status;self.busy=NO;[NSNotificationCenter.defaultCenter postNotificationName:@"WGUpdated" object:self];
        });
    });
}
@end

@interface WGList : UITableViewController<UISearchResultsUpdating>
@property(nonatomic) WGPage page;
@property(nonatomic,strong) WGModel *model;
@property(nonatomic,copy) NSArray *shown;
@property(nonatomic,strong) UISegmentedControl *sourceScope;
@end
@implementation WGList
- (void)viewDidLoad{
    [super viewDidLoad];
    self.navigationController.navigationBar.prefersLargeTitles=YES;
    if(self.page!=WGHome){
        UISearchController *search=[[UISearchController alloc] initWithSearchResultsController:nil];
        search.searchResultsUpdater=self;search.obscuresBackgroundDuringPresentation=NO;
        search.searchBar.placeholder=self.page==WGSources?@"Название или адрес":@"Название или идентификатор";
        self.navigationItem.searchController=search;self.definesPresentationContext=YES;
    }
    if(self.page==WGSources){
        self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addSource)];
        UIView *header=[[UIView alloc] initWithFrame:CGRectMake(0,0,self.tableView.bounds.size.width,52)];
        self.sourceScope=[[UISegmentedControl alloc] initWithItems:@[@"Все источники",@"Rootless"]];
        self.sourceScope.frame=CGRectInset(header.bounds,16,8);
        self.sourceScope.autoresizingMask=UIViewAutoresizingFlexibleWidth;
        self.sourceScope.selectedSegmentIndex=0;
        self.sourceScope.accessibilityLabel=@"Фильтр источников";
        [self.sourceScope addTarget:self action:@selector(filter) forControlEvents:UIControlEventValueChanged];
        [header addSubview:self.sourceScope];
        self.tableView.tableHeaderView=header;
    }
    self.refreshControl=[UIRefreshControl new];[self.refreshControl addTarget:self.model action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:@"WGUpdated" object:self.model];
    [self filter];
}
- (void)changed:(NSNotification *)note{[self.refreshControl endRefreshing];[self filter];}
- (void)updateSearchResultsForSearchController:(UISearchController *)c{[self filter];}
- (void)filter{
    NSArray *rows=@[];
    if(self.page==WGPackages)rows=self.model.available;
    if(self.page==WGInstalled)rows=self.model.installed;
    if(self.page==WGSources){
        NSMutableOrderedSet *s=[NSMutableOrderedSet orderedSetWithObject:WGSource];
        if(self.sourceScope.selectedSegmentIndex==1){
            [s addObjectsFromArray:self.model.rootlessSources];
        }else{
            [s addObjectsFromArray:self.model.configured];
            [s addObjectsFromArray:self.model.sources];
        }
        rows=s.array;
    }
    NSString *query=self.navigationItem.searchController.searchBar.text?:@"";
    self.shown=!query.length?rows:[rows filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id item,NSDictionary *bindings){
        if([item isKindOfClass:NSString.class])return [item localizedCaseInsensitiveContainsString:query];
        return [item[@"name"] localizedCaseInsensitiveContainsString:query] || [item[@"package"] localizedCaseInsensitiveContainsString:query];
    }]];
    if(self.page!=WGHome && !self.shown.count){
        UILabel *empty=[UILabel new];empty.numberOfLines=0;empty.textAlignment=NSTextAlignmentCenter;empty.textColor=UIColor.secondaryLabelColor;
        empty.text=query.length?@"Совпадений нет":self.model.status;self.tableView.backgroundView=empty;
    }else self.tableView.backgroundView=nil;
    [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return self.page==WGHome?2:1;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return self.page==WGHome?(s==0?1:3):self.shown.count;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return self.page==WGHome && s==1?@"Управление пакетами":nil;}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
    UITableViewCell *cell=[t dequeueReusableCellWithIdentifier:@"row"];
    if(!cell)cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"row"];
    cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;cell.textLabel.textColor=UIColor.labelColor;
    cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;cell.detailTextLabel.numberOfLines=2;cell.imageView.image=nil;cell.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;
    if(self.page==WGHome){
        if(p.section==0){
            cell.textLabel.text=@"Magisk";cell.detailTextLabel.text=@"Независимый APT-клиент для iOS · Winter";
            cell.imageView.image=[[UIImage imageNamed:@"Badge"] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
            cell.backgroundColor=teal();cell.textLabel.textColor=UIColor.whiteColor;cell.detailTextLabel.textColor=UIColor.whiteColor;
        }else{
            cell.textLabel.text=@[@"Каталог пакетов",@"Установленные пакеты",@"Источники"][p.row];
            cell.detailTextLabel.text=@[[NSString stringWithFormat:@"%lu доступно",(unsigned long)self.model.available.count],self.model.status,[NSString stringWithFormat:@"%lu подключено",(unsigned long)self.model.configured.count]][p.row];
            cell.imageView.image=[UIImage systemImageNamed:@[@"shippingbox",@"internaldrive",@"square.stack.3d.up"][p.row]];
        }
    }else if(self.page==WGSources){
        NSString *s=self.shown[p.row];cell.textLabel.text=[s isEqual:WGSource]?@"Winter Glass":[NSURL URLWithString:s].host;
        BOOL active=[self.model.configured containsObject:s];cell.detailTextLabel.text=s;
        cell.imageView.image=[UIImage systemImageNamed:active?@"checkmark.circle.fill":@"plus.circle"];
    }else{
        NSDictionary *d=self.shown[p.row];cell.textLabel.text=d[@"name"];cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@",d[@"version"]?:@"—",d[@"package"]];
        cell.imageView.image=[UIImage systemImageNamed:self.model.versions[d[@"package"]]?@"checkmark.circle":@"shippingbox"];
    }
    return cell;
}
- (void)confirmSource:(NSString *)url{
    if(!validSource(url)){message(self,@"Адрес источника",@"Введи полный HTTPS-адрес репозитория.");return;}
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Источник APT" message:url preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Открыть в Sileo" style:UIAlertActionStyleDefault handler:^(id item){handoff(self,@"source",url);}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Скопировать адрес" style:UIAlertActionStyleDefault handler:^(id item){UIPasteboard.generalPasteboard.string=url;}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)addSource{
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Добавить источник" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"https://";f.keyboardType=UIKeyboardTypeURL;f.autocapitalizationType=UITextAutocapitalizationTypeNone;f.autocorrectionType=UITextAutocorrectionTypeNo;}];
    [a addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Продолжить" style:UIAlertActionStyleDefault handler:^(id x){
        NSString *url=[a.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(validSource(url))handoff(self,@"source",url);else dispatch_async(dispatch_get_main_queue(),^{message(self,@"Проверь адрес",@"Нужен полный HTTPS-адрес источника.");});
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
    [t deselectRowAtIndexPath:p animated:YES];
    if(self.page==WGHome){
        if(p.section==0){message(self,[@"Magisk · Winter " stringByAppendingString:[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]],@"Клиент APT для iOS. Иллюстрация Magisk — topjohnwu и участники проекта, GPLv3+. Независимая разработка Winter.");return;}
        self.tabBarController.selectedIndex=[@[@1,@3,@2][p.row] integerValue];return;
    }
    if(self.page==WGSources){[self confirmSource:self.shown[p.row]];return;}
    WGDetails *detail=[[WGDetails alloc] initWithStyle:UITableViewStyleInsetGrouped];
    NSDictionary *d=self.shown[p.row];detail.package=d;detail.installedVersion=self.model.versions[d[@"package"]];
    [self.navigationController pushViewController:detail animated:YES];
}
@end

@interface WGApplication : UIResponder<UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) WGModel *model;
@end
@implementation WGApplication
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options{
    self.model=[WGModel new];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(transactionFinished:) name:@"WGTransactionFinished" object:nil];
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];self.window.tintColor=teal();
    UITabBarController *tabs=[UITabBarController new];NSMutableArray *pages=[NSMutableArray array];
    NSArray *titles=@[@"Обзор",@"Пакеты",@"Источники",@"Установлено"],*icons=@[@"house",@"shippingbox",@"square.stack.3d.up",@"internaldrive"];
    for(NSInteger n=0;n<4;n++){
        WGList *list=[[WGList alloc] initWithStyle:UITableViewStyleInsetGrouped];list.page=n;list.model=self.model;list.title=titles[n];
        UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:list];nav.tabBarItem=[[UITabBarItem alloc] initWithTitle:titles[n] image:[UIImage systemImageNamed:icons[n]] tag:n];
        [pages addObject:nav];
    }
    tabs.viewControllers=pages;self.window.rootViewController=tabs;[self.window makeKeyAndVisible];return YES;
}
- (void)transactionFinished:(NSNotification *)note{[self.model refresh];}
- (void)applicationDidBecomeActive:(UIApplication *)application{[self.model refresh];}
@end

int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(WGApplication.class));}}
