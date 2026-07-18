import { Api, AppConstants } from 'common';
import { promptAction } from '@kit.ArkUI';

@Component
export struct PrivacyConsentDialog {
  onAgree: () => void = () => {};
  onExit: () => void = () => {};
  onOpenPrivacy: () => void = () => {};
  onOpenAgreement: () => void = () => {};

  build() {
    Column() {
      Blank()

      Column({ space: 16 }) {
        Text('欢迎您使用轻赞客户端!')
          .fontSize(19)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppConstants.TEXT_PRIMARY)
          .textAlign(TextAlign.Center)
          .maxLines(2)

        Text() {
          Span('为了更好地为您提供相关服务，我们会根据您使用服务的具体功能需要，收集必要的用户信息。')
            .fontColor(AppConstants.TEXT_SECONDARY)
          Span('当前应用会获取陀螺仪传感器、加速度传感器、重力传感器信息。')
            .fontColor(AppConstants.TEXT_SECONDARY)
          Span('您可通过阅读')
            .fontColor(AppConstants.TEXT_SECONDARY)
          Span('《隐私政策》')
            .fontColor('#1677FF')
            .fontWeight(FontWeight.Medium)
            .onClick(() => {
              this.onOpenPrivacy();
            })
          Span('和')
            .fontColor(AppConstants.TEXT_SECONDARY)
          Span('《用户协议》')
            .fontColor('#1677FF')
            .fontWeight(FontWeight.Medium)
            .onClick(() => {
              this.onOpenAgreement();
            })
          Span('了解我们收集、使用、存储和共享个人信息的情况，以及对您个人隐私的保护措施。')
            .fontColor(AppConstants.TEXT_SECONDARY)
        }
        .fontSize(14)
        .lineHeight(22)
        .textAlign(TextAlign.Start)

        Text('轻赞客户端深知个人信息对您的重要性，我们将以最高标准遵守法律法规要求，尽全力保护您的个人信息安全。如您同意，请点击“同意”开始接受。')
          .fontSize(14)
          .lineHeight(22)
          .fontColor(AppConstants.TEXT_SECONDARY)

        Row({ space: 12 }) {
          Button('不同意')
            .layoutWeight(1)
            .height(44)
            .backgroundColor('#EEEEEE')
            .fontColor(AppConstants.TEXT_SECONDARY)
            .onClick(() => {
              this.onExit();
            })
          Button('同意')
            .layoutWeight(1)
            .height(44)
            .backgroundColor(AppConstants.BRAND_COLOR)
            .fontColor(Color.White)
            .onClick(() => {
              this.onAgree();
            })
        }
        .width('100%')
      }
      .width('86%')
      .constraintSize({ maxWidth: 420 })
      .padding(22)
      .borderRadius(16)
      .backgroundColor(Color.White)

      Blank()
    }
    .width('100%')
    .height('100%')
    .padding({ left: 12, right: 12 })
    .backgroundColor('#66000000')
  }
}

/**
 * 问题反馈（弹窗）：PRD 仅要求提示邮箱，这里额外提供应用内提交（走 /api/v1/feedback）。
 */
@CustomDialog
export struct FeedbackDialog {
  controller: CustomDialogController;
  @State content: string = '';
  @State submitting: boolean = false;

  build() {
    Column({ space: 14 }) {
      Text('问题反馈').fontSize(17).fontWeight(FontWeight.Bold)
      Text(`请发邮件至 ${AppConstants.FEEDBACK_EMAIL}`)
        .fontSize(13)
        .fontColor('#666666')
      TextArea({ placeholder: '也可以直接在这里描述问题…', text: this.content })
        .height(100)
        .onChange((value: string) => {
          this.content = value;
        })
      Row({ space: 12 }) {
        Button('取消')
          .layoutWeight(1)
          .backgroundColor('#EEEEEE')
          .fontColor('#666666')
          .onClick(() => {
            this.controller.close();
          })
        Button(this.submitting ? '提交中…' : '提交')
          .layoutWeight(1)
          .backgroundColor(AppConstants.BRAND_COLOR)
          .onClick(async () => {
            if (this.submitting) {
              return;
            }
            if (this.content.trim().length === 0) {
              promptAction.showToast({ message: '请输入反馈内容' });
              return;
            }
            this.submitting = true;
            try {
              await Api.submitFeedback(this.content.trim(), '');
              promptAction.showToast({ message: '反馈已提交，感谢支持！' });
              this.controller.close();
            } catch (e) {
              promptAction.showToast({ message: '提交失败，请稍后重试' });
            } finally {
              this.submitting = false;
            }
          })
      }
    }
    .padding(20)
    .width('85%')
    .borderRadius(16)
    .backgroundColor(Color.White)
  }
}

/**
 * 联系客服（弹窗）
 */
@CustomDialog
export struct ContactDialog {
  controller: CustomDialogController;

  build() {
    Column({ space: 14 }) {
      Text('联系客服').fontSize(17).fontWeight(FontWeight.Bold)
      Text(`客服联系方式：\n邮箱 ${AppConstants.SERVICE_EMAIL}`)
        .fontSize(14)
        .fontColor('#666666')
        .textAlign(TextAlign.Center)
      Button('我知道了')
        .width('60%')
        .backgroundColor(AppConstants.BRAND_COLOR)
        .onClick(() => {
          this.controller.close();
        })
    }
    .padding(20)
    .width('80%')
    .borderRadius(16)
    .backgroundColor(Color.White)
  }
}

/**
 * 退出挽留（弹窗）：首页返回手势第一次弹出，做挽留；框内再划一次返回手势才真正退出
 * （退出逻辑在 Index 的 onWillDismiss(PRESS_BACK) 里处理；这里的「退出」按钮走 onExit 回调）。
 */
@CustomDialog
export struct ExitConfirmDialog {
  controller: CustomDialogController;
  onExit: () => void = () => {};

  build() {
    Column({ space: 16 }) {
      Text('再玩一会儿吧～')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppConstants.TEXT_PRIMARY)
      Text('真的要退出轻赞了吗？再划一次返回就退出啦。')
        .fontSize(14)
        .fontColor(AppConstants.TEXT_SECONDARY)
        .textAlign(TextAlign.Center)
        .maxLines(2)
      Row({ space: 12 }) {
        Button('退出')
          .layoutWeight(1)
          .backgroundColor('#EEEEEE')
          .fontColor(AppConstants.TEXT_SECONDARY)
          .onClick(() => {
            this.controller.close();
            this.onExit();
          })
        Button('再玩一会儿')
          .layoutWeight(1)
          .backgroundColor(AppConstants.BRAND_COLOR)
          .onClick(() => {
            this.controller.close();
          })
      }
    }
    .padding(20)
    .width('80%')
    .borderRadius(16)
    .backgroundColor(Color.White)
  }
}
