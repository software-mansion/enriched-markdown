#import "ENRMFormattingRange.h"

@implementation ENRMFormattingRange

+ (instancetype)rangeWithType:(ENRMInputStyleType)type range:(NSRange)range
{
  return [self rangeWithType:type range:range url:nil];
}

+ (instancetype)rangeWithType:(ENRMInputStyleType)type range:(NSRange)range url:(nullable NSString *)url
{
  ENRMFormattingRange *formattingRange = [[ENRMFormattingRange alloc] init];
  formattingRange.type = type;
  formattingRange.range = range;
  formattingRange.url = url;
  return formattingRange;
}

+ (instancetype)imageRangeAtLocation:(NSUInteger)location url:(NSString *)url alt:(NSString *)alt
{
  ENRMFormattingRange *image = [self rangeWithType:ENRMInputStyleTypeImage range:NSMakeRange(location, 1) url:url];
  image.alt = alt;
  return image;
}

- (instancetype)rangeMovedTo:(NSRange)range
{
  ENRMFormattingRange *moved = [self copy];
  moved.range = range;
  return moved;
}

- (BOOL)isImageOnPlaceholderInText:(NSString *)text
{
  return _type == ENRMInputStyleTypeImage && _range.length == 1 && NSMaxRange(_range) <= text.length &&
         [text characterAtIndex:_range.location] == kENRMImagePlaceholder;
}

- (id)copyWithZone:(NSZone *)zone
{
  ENRMFormattingRange *copy = [[ENRMFormattingRange allocWithZone:zone] init];
  copy.type = _type;
  copy.range = _range;
  copy.url = [_url copy];
  copy.alt = [_alt copy];
  return copy;
}

@end
