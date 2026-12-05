#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>

extern void MSHookMessageEx(Class, SEL, IMP, IMP *);
static NSString *const moduleDirectory = @"/var/jb/Library/WinterGlass/Modules";
static char layersKey;

@interface WGDecoration : CALayer
@property(nonatomic,copy) NSString *decorationStyle;
@property(nonatomic,strong) UIColor *ink;
@end

@implementation WGDecoration
- (void)drawInContext:(CGContextRef)c {
    CGFloat w=self.bounds.size.width, h=self.bounds.size.height;
    if(w<6 || h<6) return;
    CGFloat inset=1.5, radius=MIN(19,MIN(w,h)*0.34);
    CGRect frame=CGRectInset(self.bounds,inset,inset);
    NSString *s=self.decorationStyle;
    UIColor *color=self.ink;
    CGContextSetLineCap(c,kCGLineCapRound);
    void (^line)(CGFloat,CGFloat,CGFloat,CGFloat,CGFloat,CGFloat)=
    ^(CGFloat x,CGFloat y,CGFloat x2,CGFloat y2,CGFloat width,CGFloat opacity){
        CGContextSetStrokeColorWithColor(c,[color colorWithAlphaComponent:opacity].CGColor);
        CGContextSetLineWidth(c,width);
        CGContextMoveToPoint(c,x,y); CGContextAddLineToPoint(c,x2,y2); CGContextStrokePath(c);
    };
    void (^rounded)(CGRect,CGFloat,CGFloat,BOOL)=^(CGRect r,CGFloat curve,CGFloat alpha,BOOL fill){
        if(r.size.width<=0 || r.size.height<=0) return;
        CGPathRef p=CGPathCreateWithRoundedRect(r,curve,curve,NULL);
        CGContextAddPath(c,p); CGPathRelease(p);
        if(fill){CGContextSetFillColorWithColor(c,[color colorWithAlphaComponent:alpha].CGColor); CGContextFillPath(c);}
        else {CGContextSetStrokeColorWithColor(c,[color colorWithAlphaComponent:alpha].CGColor); CGContextSetLineWidth(c,0.9); CGContextStrokePath(c);}
    };
    if([s isEqual:@"outline"] || [s isEqual:@"doubleRing"]) {
        rounded(frame,radius,0.67,NO);
        if([s isEqual:@"doubleRing"]) rounded(CGRectInset(frame,2.4,2.4),MAX(2,radius-2),0.32,NO);
    } else if([s isEqual:@"underlay"] || [s isEqual:@"mist"]) {
        rounded(frame,radius,[s isEqual:@"underlay"]?0.34:0.11,YES);
    } else if([s isEqual:@"wash"] || [s isEqual:@"spectrum"] || [s isEqual:@"glint"]) {
        BOOL strip=[s isEqual:@"spectrum"], glint=[s isEqual:@"glint"];
        CGRect area=strip?CGRectMake(w*.13,h-3,w*.74,1.8):glint?CGRectMake(w*.18,2,w*.64,1.5):frame;
        UIBezierPath *path=[UIBezierPath bezierPathWithRoundedRect:area cornerRadius:(strip||glint)?1:radius];
        CGContextAddPath(c,path.CGPath); CGContextClip(c);
        UIColor *end=strip?[UIColor colorWithRed:1 green:.61 blue:.85 alpha:.85]:[color colorWithAlphaComponent:0.0];
        NSArray *colors=@[(id)[color colorWithAlphaComponent:strip?.9:glint?.8:.24].CGColor,(id)end.CGColor];
        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)colors,NULL);
        CGContextDrawLinearGradient(c,gradient,area.origin,CGPointMake(CGRectGetMaxX(area),CGRectGetMaxY(area)),0);
        CGGradientRelease(gradient); CGColorSpaceRelease(space);
    } else if([s isEqual:@"rails"] || [s isEqual:@"leading"]) {
        line(3,h*.31,3,h*.69,2,.80);
        if([s isEqual:@"rails"]) line(w-3,h*.31,w-3,h*.69,2,.80);
    } else if([s isEqual:@"tab"]) {
        line(w*.16,3,w*.36,3,2.5,.9);
    } else if([s isEqual:@"dots"] || [s isEqual:@"pearl"]) {
        BOOL single=[s isEqual:@"pearl"]; NSInteger count=single?1:3;
        for(NSInteger n=0;n<count;n++){
            CGFloat x=single?w*.78:w*.5+(n-1)*4;
            rounded(CGRectMake(x-1,single?h*.23:h-4,2.2,2.2),1.1,.9,YES);
        }
    } else if([s isEqual:@"wings"]) {
        line(1,h*.5,w*.12,h*.5,1.1,.8); line(w*.88,h*.5,w-1,h*.5,1.1,.8);
    } else if([s isEqual:@"brackets"]) {
        CGFloat a=MIN(8,MIN(w,h)/5), b=4;
        for(int i=0;i<4;i++){
            CGFloat x=(i&1)?w-b:b,y=(i&2)?h-b:b;
            line(x,y,x+((i&1)?-a:a),y,1.2,.7); line(x,y,x,y+((i&2)?-a:a),1.2,.7);
        }
    } else if([s isEqual:@"circle"] || [s isEqual:@"arc"]) {
        CGFloat r=MIN(w,h)/2-2;
        CGContextSetStrokeColorWithColor(c,[color colorWithAlphaComponent:.7].CGColor);
        CGContextSetLineWidth(c,[s isEqual:@"arc"]?2:1);
        CGContextAddArc(c,w/2,h/2,r,[s isEqual:@"arc"]?0.2:0,[s isEqual:@"arc"]?M_PI-.2:2*M_PI,0);
        CGContextStrokePath(c);
    } else if([s isEqual:@"grip"]) {
        line(w*.41,4,w*.59,4,2,.72);
    } else if([s isEqual:@"underline"] || [s isEqual:@"baseline"]) {
        CGFloat margin=[s isEqual:@"underline"]?.31:.11;
        line(w*margin,h-1.6,w*(1-margin),h-1.6,1,.72);
    }
}
@end

static void decorate(UIView *view,NSArray<NSDictionary *> *modules) {
    if(!view.window) return;
    NSMutableDictionary *layers=objc_getAssociatedObject(view,&layersKey);
    if(!layers){
        layers=[NSMutableDictionary dictionary];
        objc_setAssociatedObject(view,&layersKey,layers,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for(NSDictionary *module in modules){
        NSString *key=module[@"id"], *style=module[@"style"];
        WGDecoration *layer=layers[key];
        if(!layer){
            layer=[WGDecoration layer]; layer.decorationStyle=style;
            unsigned rgb=[module[@"rgb"] unsignedIntValue];
            layer.ink=[UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
            layer.contentsScale=view.window.screen.scale;
            layer.needsDisplayOnBoundsChange=YES;
            if([style isEqual:@"underlay"]) [view.layer insertSublayer:layer atIndex:0];
            else [view.layer addSublayer:layer];
            layers[key]=layer;
        }
        layer.hidden=UIAccessibilityIsReduceTransparencyEnabled() &&
            ([@[@"wash",@"mist",@"underlay"] containsObject:style]);
        if(!CGRectEqualToRect(layer.frame,view.bounds)){
            layer.frame=view.bounds; [layer setNeedsDisplay];
        }
    }
    [CATransaction commit];
}

__attribute__((constructor)) static void startWinterGlass(void) {
    @autoreleasepool {
        if(![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.springboard"] ||
           NSProcessInfo.processInfo.operatingSystemVersion.majorVersion!=16) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSMutableDictionary<NSString *,NSMutableArray *> *targets=[NSMutableDictionary dictionary];
            NSArray *files=[[NSFileManager defaultManager] contentsOfDirectoryAtPath:moduleDirectory error:nil];
            for(NSString *file in [files sortedArrayUsingSelector:@selector(compare:)]){
                if(![file.pathExtension isEqual:@"plist"])continue;
                NSDictionary *m=[NSDictionary dictionaryWithContentsOfFile:[moduleDirectory stringByAppendingPathComponent:file]];
                if(![m[@"id"] isKindOfClass:NSString.class] || ![m[@"style"] isKindOfClass:NSString.class] ||
                   ![m[@"classes"] isKindOfClass:NSArray.class] || ![m[@"rgb"] isKindOfClass:NSNumber.class]) continue;
                for(NSString *name in m[@"classes"]){
                    if(![name isKindOfClass:NSString.class]) continue;
                    if(!targets[name]) targets[name]=[NSMutableArray array];
                    [targets[name] addObject:m];
                }
            }
            [targets enumerateKeysAndObjectsUsingBlock:^(NSString *name,NSArray *modules,BOOL *stop){
                Class cls=NSClassFromString(name);
                SEL layout=@selector(layoutSubviews);
                if(!cls || ![cls isSubclassOfClass:UIView.class] || !class_getInstanceMethod(cls,layout))return;
                __block IMP original=NULL;
                IMP replacement=imp_implementationWithBlock(^(UIView *view){
                    if(original) ((void(*)(id,SEL))original)(view,layout);
                    if(NSThread.isMainThread) decorate(view,modules);
                });
                MSHookMessageEx(cls,layout,replacement,&original);
            }];
        });
    }
}
