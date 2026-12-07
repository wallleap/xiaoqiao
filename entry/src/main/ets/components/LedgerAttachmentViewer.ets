import { ImageViewerAdapter, ImageViewerItemView, ImageViewerPageParams, ImageViewerSpec, PhotoViewModel }
  from '@hxa-atpc/multiloaderimageviewer';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { LedgerAttachment } from '../domain/model/LedgerAttachment';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';

@Observed
export class LedgerAttachmentActions {
  readonly copy: (attachment: LedgerAttachment) => void;
  readonly save: (attachment: LedgerAttachment) => void;
  preparingAttachmentId: string = '';

  constructor(copy: (attachment: LedgerAttachment) => void, save: (attachment: LedgerAttachment) => void) {
    this.copy = copy;
    this.save = save;
  }
}

@Component
export struct GallerySaveOverlay {
  @ObjectLink actions: LedgerAttachmentActions;
  @Prop attachmentId: string = '';
  @Prop compact: boolean = false;

  build() {
    Stack() {
      if (this.attachmentId.length > 0 && this.actions.preparingAttachmentId === this.attachmentId) {
        Column({ space: 8 }) {
          LoadingProgress().width(this.compact ? 22 : 30).height(this.compact ? 22 : 30)
            .color($r('app.color.xq_font_on_primary')).accessibilityLevel('no')
          if (!this.compact) {
            Text($r('app.string.attachment_gallery_preparing')).fontSize('14fp')
              .fontColor($r('app.color.xq_font_on_primary'))
          }
        }.width('100%').height('100%').justifyContent(FlexAlign.Center)
          .backgroundColor('#88000000')
          .accessibilityText($r('app.string.attachment_gallery_preparing'))
      }
    }.hitTestBehavior(HitTestMode.None)
  }
}

export class LedgerAttachmentViewerSession {
  readonly attachments: LedgerAttachment[];
  readonly actions: LedgerAttachmentActions;
  readonly menuOptions: ContextMenuOptions;
  readonly publicLinkHashes: string[];

  constructor(attachments: LedgerAttachment[], actions: LedgerAttachmentActions, menuOptions: ContextMenuOptions,
    publicLinkHashes: string[]) {
    this.attachments = attachments;
    this.actions = actions;
    this.menuOptions = menuOptions;
    this.publicLinkHashes = publicLinkHashes;
  }
}

function emphasizedSymbol(src: Resource): SymbolGlyphModifier {
  const modifier = new SymbolGlyphModifier(src);
  modifier.fontColor([$r('app.color.xq_font_emphasize')]);
  return modifier;
}

@Builder
function attachmentActionItems(attachment: LedgerAttachment, actions: LedgerAttachmentActions,
  hasPublicLink: boolean, onAction?: () => void) {
  if (hasPublicLink) {
    MenuItem({ symbolStartIcon: emphasizedSymbol($r('sys.symbol.rectangle_on_rectangle')), content: $r('app.string.attachment_copy_link') })
      .contentFontColor($r('app.color.xq_font_emphasize'))
      .onClick(() => { actions.copy(attachment); if (onAction !== undefined) { onAction(); } })
  }
  if (attachment.mimeType !== 'application/pdf') {
    MenuItem({ symbolStartIcon: emphasizedSymbol($r('sys.symbol.square_and_arrow_down')), content: $r('app.string.attachment_save_gallery') })
      .contentFontColor($r('app.color.xq_font_emphasize'))
      .onClick(() => { actions.save(attachment); if (onAction !== undefined) { onAction(); } })
  }
}

@Builder
export function attachmentActionsMenu(attachment: LedgerAttachment, actions: LedgerAttachmentActions,
  hasPublicLink: boolean, onAction?: () => void) {
  if (hasPublicLink || attachment.mimeType !== 'application/pdf') {
    Menu() {
      attachmentActionItems(attachment, actions, hasPublicLink, onAction)
    }
  }
}

@Builder
export function ledgerAttachmentViewer(params: ImageViewerPageParams) {
  LedgerAttachmentViewer({
    session: ImageViewerSpec.getInstance().extras['ledgerAttachments'] as LedgerAttachmentViewerSession,
    closeViewer: params.closeViewer
  })
}

@Component
struct LedgerAttachmentViewer {
  session: LedgerAttachmentViewerSession | undefined = undefined;
  closeViewer: () => void = () => {};
  @State private index: number = ImageViewerSpec.getInstance().position;
  @State private disableSwipe: boolean = false;
  private readonly adapter: ImageViewerAdapter = new ImageViewerAdapter(ImageViewerSpec.getInstance().listData);
  private readonly models: PhotoViewModel[] = ImageViewerSpec.getInstance().listData.map(() => new PhotoViewModel());

  aboutToAppear(): void {
    this.adapter.setOnItemClickListener({ onClick: () => { this.closeViewer(); } });
  }

  private popupMenuOptions(): MenuOptions {
    const options: MenuOptions = { borderRadius: 20 };
    if (this.session !== undefined) {
      applyPopupMaterial(options, this.session.menuOptions.systemMaterial);
    }
    return options;
  }

  private changePage(index: number): void {
    this.models[this.index]?.reset();
    this.index = index;
    this.disableSwipe = this.models[index]?.isDisableSwipe ?? false;
  }

  @Builder
  private pageMenu(index: number) {
    if (this.session !== undefined) {
      attachmentActionsMenu(this.session.attachments[index], this.session.actions,
        this.session.publicLinkHashes.includes(this.session.attachments[index].sha256))
    }
  }

  /**
   * The zoomable image swallows long-press, so actions also expose through the
   * tap-triggered system menu — menu popups support light-sense material page-wide.
   */
  @Builder
  private popupMenu() {
    if (this.session !== undefined && this.index < this.session.attachments.length) {
      attachmentActionsMenu(this.session.attachments[this.index], this.session.actions,
        this.session.publicLinkHashes.includes(this.session.attachments[this.index].sha256))
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Swiper() {
        ForEach(this.models, (model: PhotoViewModel, index: number) => {
          Stack() {
            ImageViewerItemView({ model: model, adapter: this.adapter, index: index, currentSharedIndex: this.index,
              itemModel: this.adapter.getItem(index), onDisableSwipeChanged: (disabled: boolean) => {
                if (index === this.index) { this.disableSwipe = disabled; }
              } })
            if (this.session !== undefined) {
              GallerySaveOverlay({ actions: this.session.actions, attachmentId: this.session.attachments[index].id })
            }
          }.width('100%').height('100%')
            .bindContextMenu(() => { this.pageMenu(index); }, ResponseType.LongPress, this.session?.menuOptions)
        }, (_model: PhotoViewModel, index: number) => index.toString())
      }.width('100%').height('100%').index(this.index).loop(false).indicator(false)
        .disableSwipe(this.disableSwipe).effectMode(EdgeEffect.Spring).cachedCount(1)
        .onChange((index: number) => { this.changePage(index); })
      if (this.models.length > 1) {
        Text((this.index + 1).toString() + '/' + this.models.length.toString())
          .fontSize(ImageViewerSpec.getInstance().themeConfig.indicatorTextSize)
          .fontColor(ImageViewerSpec.getInstance().themeConfig.indicatorTextColor)
          .margin({ bottom: ImageViewerSpec.getInstance().themeConfig.indicatorMarginBottom })
          .hitTestBehavior(HitTestMode.None)
      }
      if (this.session !== undefined) {
        Row() {
          Blank()
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.lucide_ellipsis1')).width(22).height(22).fillColor(Color.White).draggable(false)
          }.width(40).height(40).backgroundColor('#59000000')
            .id('attachment-viewer-actions')
            .bindMenu(this.popupMenu, this.popupMenuOptions())
            .accessibilityText($r('app.string.attachment_actions'))
        }.width('100%').padding({ right: 20, bottom: 28 })
      }
    }.width('100%').height('100%')
  }
}
